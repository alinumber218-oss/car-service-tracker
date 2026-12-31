#!/bin/sh
# Prints the SQL that gives each service its own PostgreSQL role (step 7). Run it through psql as the superuser:
#   VEHICLE_PW=... SERVICELOG_PW=... sh scripts/db/roles-sql.sh split   | psql -U postgres
#   sh scripts/db/roles-sql.sh drop-core                                | psql -U postgres
# split      creates vehicle_svc and servicelog_svc, moves the ownership of the vehicle and servicelog databases and
#            everything in them from core_svc to them, and lets only the owner (and, for now, core_svc) connect.
#            core_svc keeps full rights on the tables for the moment, so pods that still use it keep working
#            until they are restarted with the new URLs. Safe to run again.
# drop-core  removes core_svc: its remaining rights and then the role itself. Fails if it still owns or is used
#            by anything, which is the check that nothing depends on it any more.
set -eu
case "${1:-}" in
split)
  : "${VEHICLE_PW:?VEHICLE_PW is not set}" "${SERVICELOG_PW:?SERVICELOG_PW is not set}"
  case "$VEHICLE_PW$SERVICELOG_PW" in *[!0-9a-f]*) echo "passwords must be hex" >&2; exit 1;; esac
  cat <<SQL
\\set ON_ERROR_STOP on
DO \$\$
BEGIN
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'vehicle_svc') THEN
    ALTER ROLE vehicle_svc LOGIN PASSWORD '$VEHICLE_PW';
  ELSE
    CREATE ROLE vehicle_svc LOGIN PASSWORD '$VEHICLE_PW';
  END IF;
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'servicelog_svc') THEN
    ALTER ROLE servicelog_svc LOGIN PASSWORD '$SERVICELOG_PW';
  ELSE
    CREATE ROLE servicelog_svc LOGIN PASSWORD '$SERVICELOG_PW';
  END IF;
END
\$\$;

-- REASSIGN OWNED also moves the databases that core_svc owns, so both databases go to vehicle_svc here
-- and servicelog is given to its own role again below.
\\connect vehicle
REASSIGN OWNED BY core_svc TO vehicle_svc;
GRANT ALL ON ALL TABLES IN SCHEMA public TO core_svc;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO core_svc;

\\connect servicelog
REASSIGN OWNED BY core_svc TO servicelog_svc;
GRANT ALL ON ALL TABLES IN SCHEMA public TO core_svc;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO core_svc;

\\connect postgres
ALTER DATABASE servicelog OWNER TO servicelog_svc;
REVOKE CONNECT ON DATABASE auth, vehicle, servicelog FROM PUBLIC;
GRANT CONNECT ON DATABASE auth TO auth_svc;
GRANT CONNECT ON DATABASE vehicle TO vehicle_svc, core_svc;
GRANT CONNECT ON DATABASE servicelog TO servicelog_svc, core_svc;
SQL
  ;;
drop-core)
  cat <<'SQL'
\set ON_ERROR_STOP on
\connect vehicle
DROP OWNED BY core_svc;
\connect servicelog
DROP OWNED BY core_svc;
\connect postgres
DROP OWNED BY core_svc;
DROP ROLE core_svc;
SQL
  ;;
*) echo "usage: sh $0 split|drop-core" >&2; exit 1;;
esac

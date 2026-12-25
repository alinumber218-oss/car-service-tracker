#!/bin/sh
# Runs "liquibase update" for each  VARIABLE:folder  pair given as an argument.
#   VARIABLE   name of an environment variable holding a PostgreSQL URL,
#              postgresql://user:password@host:port/database   (the form the services already use)
#   folder     the changelog folder, relative to /liquibase/changelog ("." for the root one)
# Examples:   run-migrations.sh DATABASE_URL:.
#             run-migrations.sh VEHICLE_DATABASE_URL:vehicle SERVICELOG_DATABASE_URL:servicelog
# The URL is split into the pieces Liquibase wants and handed over through environment variables,
# not the command line. Passwords containing  @  :  /  are not supported (generated ones are hex).
set -eu
[ "$#" -ge 1 ] || { echo "usage: $0 VARIABLE:folder [VARIABLE:folder ...]" >&2; exit 2; }

for pair in "$@"; do
  var=${pair%%:*}; dir=${pair#*:}
  eval "url=\${$var:-}"
  [ -n "$url" ] || { echo "environment variable $var is empty or not set" >&2; exit 2; }
  rest=${url#*://}
  case "$rest" in *@*/*) ;; *) echo "$var is not of the form postgresql://user:password@host:port/database" >&2; exit 2;; esac
  userinfo=${rest%%@*}; hostpart=${rest#*@}
  user=${userinfo%%:*}; pass=${userinfo#*:}
  hostport=${hostpart%%/*}; db=${hostpart#*/}; db=${db%%\?*}
  host=${hostport%%:*}; port=${hostport#*:}
  [ "$port" != "$hostport" ] || port=5432

  file="$dir/changelog.xml"; [ "$dir" != "." ] || file="changelog.xml"
  echo "== $db on $host:$port as $user (changelog: $file)"
  LIQUIBASE_COMMAND_URL="jdbc:postgresql://$host:$port/$db" \
  LIQUIBASE_COMMAND_USERNAME="$user" \
  LIQUIBASE_COMMAND_PASSWORD="$pass" \
  LIQUIBASE_COMMAND_CHANGELOG_FILE="$file" \
    /liquibase/liquibase --search-path=/liquibase/changelog update
done

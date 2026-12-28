#!/bin/sh
# Downloads the PostgreSQL JDBC driver named in db/liquibase/versions.env through the Nexus Maven proxy,
# checks its SHA-256 and puts it where the Dockerfile copies it from: db/liquibase/driver/postgresql.jar.
# Doing this in the job (or on your Mac) means the image build itself needs no network at all.
# Plain POSIX sh: it runs in the alpine docker job image as well as on macOS.
#   sh scripts/liquibase/fetch-driver.sh
set -eu
cd "$(dirname "$0")/../.."
. ./db/liquibase/versions.env
MAVEN_URL="${MAVEN_URL:-http://ali-devops:8081/repository/maven-central}"
url="$MAVEN_URL/org/postgresql/postgresql/$PGJDBC_VERSION/postgresql-$PGJDBC_VERSION.jar"
dest=db/liquibase/driver/postgresql.jar
mkdir -p db/liquibase/driver

echo "fetching $url"
if command -v curl >/dev/null 2>&1; then
  code=$(curl -s -m 300 -o "$dest" -D /tmp/driver-headers.txt -w '%{http_code}' "$url" || true)
  if [ "$code" != "200" ]; then
    echo "Download failed: HTTP $code. Answer from the server:" >&2; head -n 12 /tmp/driver-headers.txt >&2 2>/dev/null || true
    rm -f "$dest"; exit 1
  fi
else
  if ! wget -S -T 300 -O "$dest" "$url" 2>/tmp/driver-headers.txt; then
    echo "Download failed. Answer from the server:" >&2; head -n 12 /tmp/driver-headers.txt >&2 2>/dev/null || true
    rm -f "$dest"; exit 1
  fi
fi

if command -v sha256sum >/dev/null 2>&1; then got=$(sha256sum "$dest" | cut -d' ' -f1); else got=$(shasum -a 256 "$dest" | cut -d' ' -f1); fi
if [ "$got" != "$PGJDBC_SHA256" ]; then
  echo "Checksum mismatch for postgresql-$PGJDBC_VERSION.jar: got $got, expected $PGJDBC_SHA256." >&2
  rm -f "$dest"; exit 1
fi
echo "driver ok: postgresql-$PGJDBC_VERSION.jar ($(wc -c < "$dest" | tr -d ' ') bytes, sha256 verified)"

#!/bin/bash
# Chooses and pins the versions the migration image is built from, and writes db/liquibase/versions.env:
#   - the Liquibase image tag (checked to be available through the Nexus Docker group)
#   - the PostgreSQL JDBC driver version (default: the newest release the Nexus Maven proxy knows),
#     downloaded through Nexus; its SHA-256 is recorded and its SHA-1 is checked against the one
#     Maven Central publishes
#   ./scripts/liquibase/pin-versions.sh
#   LIQUIBASE_TAG=5.0.4-alpine PGJDBC_VERSION=42.7.8 ./scripts/liquibase/pin-versions.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
NEXUS="${NEXUS_URL:-http://ali-devops:8081}"
image="${LIQUIBASE_IMAGE:-ali-devops:8081/docker-group/liquibase/liquibase}"
tag="${LIQUIBASE_TAG:-5.0.5-alpine}"
repo=${image#*/docker-group/}   # liquibase/liquibase
out=db/liquibase/versions.env
accept='application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.v2+json'
base="$NEXUS/repository/maven-central/org/postgresql/postgresql"

code=$(curl -s -m 180 -o /dev/null -w '%{http_code}' -H "Accept: $accept" "$NEXUS/v2/docker-group/$repo/manifests/$tag" || true)
[ "$code" = "200" ] || { echo "Image $repo:$tag is not available through Nexus (HTTP $code)." >&2
  echo "Try another tag, for example: LIQUIBASE_TAG=5.0.4-alpine $0" >&2; exit 1; }
echo "image   $repo:$tag is available"

ver="${PGJDBC_VERSION:-}"
if [ -z "$ver" ]; then
  meta=$(curl -sf -m 180 "$base/maven-metadata.xml") || { echo "Cannot read the driver's metadata through Nexus ($base)." >&2; exit 1; }
  ver=$(printf '%s' "$meta" | sed -n 's:.*<release>\(.*\)</release>.*:\1:p' | head -n 1)
fi
[ -n "$ver" ] || { echo "Could not find a PostgreSQL driver version." >&2; exit 1; }

tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
curl -sf -m 300 -o "$tmp" "$base/$ver/postgresql-$ver.jar" || { echo "Cannot download postgresql-$ver.jar through Nexus." >&2; exit 1; }
sha=$(shasum -a 256 "$tmp" | cut -d' ' -f1)
sha1=$(shasum -a 1 "$tmp" | cut -d' ' -f1)
published=$(curl -sf -m 60 "$base/$ver/postgresql-$ver.jar.sha1" | cut -d' ' -f1 || true)
if [ -n "$published" ] && [ "$published" != "$sha1" ]; then
  echo "The downloaded driver does not match the SHA-1 published next to it ($sha1 against $published). Not writing anything." >&2; exit 1
fi
echo "driver  postgresql-$ver.jar ($(wc -c < "$tmp" | tr -d ' ') bytes, sha256 $sha)${published:+, SHA-1 matches the published one}"

cat > "$out" <<EOT
# Written by scripts/liquibase/pin-versions.sh on $(date +%Y-%m-%d). Re-run it to move to newer versions.
LIQUIBASE_IMAGE=$image
LIQUIBASE_TAG=$tag
PGJDBC_VERSION=$ver
PGJDBC_SHA256=$sha
EOT
echo "wrote   $out"

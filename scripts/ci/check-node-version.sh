#!/bin/sh
# Fails when the Node major version differs between the CI image, the
# Dockerfiles and the root package.json "engines" field. Plain POSIX sh so it
# runs inside the alpine Node image. Also usable locally: ./scripts/ci/check-node-version.sh
set -eu
cd "$(dirname "$0")/../.."

ci=$(sed -n 's/^ *NODE_IMAGE:.*node:\([0-9][0-9]*\).*/\1/p' .gitlab-ci.yml | head -n 1)
[ -n "$ci" ] || { echo "Cannot read NODE_IMAGE from .gitlab-ci.yml"; exit 1; }
echo "CI image (.gitlab-ci.yml):        Node $ci"

fail=0
for f in services/*/Dockerfile; do
  v=$(sed -n 's/^ARG NODE_VERSION=\([0-9][0-9]*\).*/\1/p' "$f" | head -n 1)
  echo "$f: Node ${v:-?}"
  if [ "$v" != "$ci" ]; then
    echo "MISMATCH: $f uses Node ${v:-?} but CI uses Node $ci"
    fail=1
  fi
done

min=$(sed -n 's/.*"node": *">=\([0-9][0-9]*\).*/\1/p' package.json | head -n 1)
echo "package.json engines.node:        >=${min:-?}"
if [ -z "$min" ] || [ "$min" -gt "$ci" ]; then
  echo "MISMATCH: engines allows Node >=${min:-?} but CI runs Node $ci"
  fail=1
fi

[ "$fail" -eq 0 ] && echo "Node versions agree."
exit "$fail"

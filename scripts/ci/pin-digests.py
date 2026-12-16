#!/usr/bin/env python3
"""Pins every image variable in .gitlab-ci.yml to the digest Nexus serves today.

    python3 scripts/ci/pin-digests.py            show what would change (dry run)
    python3 scripts/ci/pin-digests.py --apply    rewrite .gitlab-ci.yml

Reads the digest from the Nexus Docker group with path-based routing
(NEXUS_DOCKER_HOST in .gitlab-ci.yml). Run it again to move to newer images; it
replaces an existing @sha256 pin. Nothing is written unless every lookup works.
Standard library only; run it from anywhere that can reach Nexus."""
import argparse, re, sys, urllib.error, urllib.request
from pathlib import Path

CI = Path(__file__).resolve().parents[2] / ".gitlab-ci.yml"
IMAGE_VARS = ["NODE_IMAGE", "PYTHON_IMAGE", "POSTGRES_IMAGE", "DOCKER_IMAGE", "DIND_IMAGE",
              "SONAR_IMAGE", "GITLEAKS_IMAGE", "TRIVY_IMAGE", "KUBECTL_IMAGE",
              "HELM_IMAGE", "CURL_IMAGE"]
ACCEPT = ", ".join([
    "application/vnd.docker.distribution.manifest.list.v2+json",
    "application/vnd.oci.image.index.v1+json",
    "application/vnd.docker.distribution.manifest.v2+json",
    "application/vnd.oci.image.manifest.v1+json"])

def variables(text):
    return {m.group(1): m.group(2) for m in re.finditer(r'^  ([A-Z_]+): "([^"]*)"\s*$', text, re.M)}

def expand(value, env):
    for _ in range(5):
        value = re.sub(r"\$\{([A-Z_]+)\}", lambda m: env.get(m.group(1), m.group(0)), value)
    return value

def digest_of(url):
    req = urllib.request.Request(url, method="HEAD", headers={"Accept": ACCEPT})
    with urllib.request.urlopen(req, timeout=60) as res:
        return res.headers.get("Docker-Content-Digest")

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--registry-url", help="override http://HOST for the lookups (testing)")
    a = ap.parse_args()
    text = CI.read_text()
    env = variables(text)
    results, failed = {}, False
    for name in IMAGE_VARS:
        if name not in env:
            print(f"skip    {name}: not found in {CI.name}")
            continue
        bare = re.sub(r"@sha256:[0-9a-f]{64}$", "", env[name])
        full = expand(bare, env)
        host, _, rest = full.partition("/")
        path, _, tag = rest.rpartition(":")
        if not path or "/" in tag:
            print(f"FAIL    {name}: cannot split {full}"); failed = True; continue
        base = a.registry_url or f"http://{host}"
        try:
            dig = digest_of(f"{base}/v2/{path}/manifests/{tag}")
        except (urllib.error.URLError, OSError) as e:
            print(f"FAIL    {name}: {full}: {e}"); failed = True; continue
        if not dig or not re.fullmatch(r"sha256:[0-9a-f]{64}", dig):
            print(f"FAIL    {name}: {full}: no Docker-Content-Digest header"); failed = True; continue
        old = re.search(r"@(sha256:[0-9a-f]{64})$", env[name])
        state = "same   " if old and old.group(1) == dig else ("new    " if not old else "changed")
        print(f"{state} {name}: {bare}@{dig}")
        results[name] = f"{bare}@{dig}"
    if failed:
        sys.exit("\nAt least one lookup failed, nothing was written. Check that Nexus is reachable "
                 "and that the image can be pulled through the group.")
    if not a.apply:
        print("\nDry run. Add --apply to write these pins."); return
    for name, value in results.items():
        text = re.sub(rf'^(  {name}: )"[^"]*"', lambda m: m.group(1) + '"' + value + '"', text, count=1, flags=re.M)
    text = text.replace("scripts/ci/print-digests.sh", "scripts/ci/pin-digests.py --apply")
    CI.write_text(text)
    print(f"\nWrote {len(results)} pins to {CI.name}.")

main()

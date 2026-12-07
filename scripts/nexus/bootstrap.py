#!/usr/bin/env python3
"""Create the Nexus repositories this project needs, then check them.

  python3 scripts/nexus/bootstrap.py setup           preview (changes nothing)
  python3 scripts/nexus/bootstrap.py setup --apply   create what is missing
  python3 scripts/nexus/bootstrap.py check           fetch one file per repository

Standard library only. Safe to run again: existing repositories are skipped
and never modified. Needs a Nexus administrator account.
"""
import argparse, base64, getpass, json, os, sys, urllib.error, urllib.parse, urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
API = "/service/rest/v1"


class Nexus:
    def __init__(self, url, user, password):
        self.url = url.rstrip("/")
        self.auth = "Basic " + base64.b64encode(f"{user}:{password}".encode()).decode()
        # No proxy: the server is on the local network.
        self.opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    def request(self, method, path, data=None, base=None):
        """Return (status, text). HTTP errors are returned, not raised."""
        req = urllib.request.Request(
            (base or self.url) + path, method=method,
            data=None if data is None else json.dumps(data).encode(),
            headers={"Authorization": self.auth, "Content-Type": "application/json"})
        try:
            with self.opener.open(req, timeout=120) as res:
                return res.status, res.read(2000).decode(errors="replace")
        except urllib.error.HTTPError as err:
            return err.code, err.read(2000).decode(errors="replace")
        except urllib.error.URLError as err:
            sys.exit(f"Cannot reach {base or self.url}: {err.reason}")


def build_body(repo, blob):
    """The JSON that Nexus's REST API expects for one repository."""
    kind, fmt = repo["type"], repo["format"]
    body = {"name": repo["name"], "online": True,
            "storage": {"blobStoreName": blob, "strictContentTypeValidation": True}}
    if kind == "hosted":
        body["storage"]["writePolicy"] = repo.get("writePolicy", "ALLOW")
    if kind == "group":
        body["group"] = {"memberNames": repo["members"]}
    if kind == "proxy":
        body["proxy"] = {"remoteUrl": repo["remoteUrl"], "contentMaxAge": 1440, "metadataMaxAge": 1440}
        body["negativeCache"] = {"enabled": True, "timeToLive": 1440}
        body["httpClient"] = {"blocked": False, "autoBlock": True}
    if fmt == "maven" and kind != "group":
        body["maven"] = {"versionPolicy": repo.get("versionPolicy", "RELEASE"),
                         "layoutPolicy": "PERMISSIVE", "contentDisposition": "INLINE"}
    if fmt == "docker":
        body["docker"] = {"v1Enabled": False, "forceBasicAuth": repo.get("forceBasicAuth", False)}
        if repo.get("httpPort"):
            body["docker"]["httpPort"] = repo["httpPort"]
        if kind == "proxy":
            body["dockerProxy"] = {"indexType": repo.get("dockerIndex", "REGISTRY")}
    return body


def setup(nx, cfg, apply):
    status, text = nx.request("GET", API + "/repositories")
    if status == 401:
        sys.exit("Nexus rejected the user name or password.")
    if status != 200:
        sys.exit(f"Could not list repositories: {status} {text[:300]}")
    have = {r["name"] for r in json.loads(text)}
    failed = []
    # Proxies and hosted repositories first, groups last (members must exist).
    for repo in sorted(cfg["repositories"], key=lambda r: r["type"] == "group"):
        name = repo["name"]
        if name in have:
            print("exists  " + name)
            continue
        missing = [m for m in repo.get("members", []) if m not in have]
        if missing:
            print(f"SKIPPED {name}: members not available: {', '.join(missing)}")
            failed.append(name)
            continue
        print(("create  " if apply else "would create  ") + name)
        if not apply:
            have.add(name)
            continue
        code, text = nx.request("POST", f"{API}/repositories/{repo['format']}/{repo['type']}",
                                build_body(repo, cfg["blobStore"]))
        if code in (200, 201, 204):
            have.add(name)
        else:
            print(f"FAILED  {name}: {code} {text[:300]}")
            failed.append(name)

    # Docker and npm logins need these security realms to be active.
    code, text = nx.request("GET", API + "/security/realms/active")
    if code == 200:
        active = json.loads(text)
        need = [r for r in ("DockerToken", "NpmToken") if r not in active]
        if need:
            print(("enable  " if apply else "would enable  ") + "realms " + ", ".join(need))
            if apply:
                code, text = nx.request("PUT", API + "/security/realms/active", active + need)
                if code not in (200, 204):
                    print(f"FAILED  realms: {code} {text[:300]}")
                    failed.append("realms")
        else:
            print("exists  realms DockerToken, NpmToken")
    else:
        print(f"FAILED  could not read realms: {code}")
        failed.append("realms")

    print("Done." if apply else "Dry run only. Add --apply to make these changes.")
    if failed:
        print("Problems: " + ", ".join(failed))
        sys.exit(1)


def check(nx, cfg):
    docker = next(r for r in cfg["repositories"] if r["name"] == "docker-group")
    host = urllib.parse.urlparse(nx.url).hostname
    bad = 0
    for item in cfg["checks"]:
        if item.get("docker_group"):
            code, _ = nx.request("GET", "/v2/", base=f"http://{host}:{docker['httpPort']}")
            ok = code in (200, 401)  # 401 is the normal "log in first" answer
        else:
            code, _ = nx.request("GET", item["path"])
            ok = code == 200
        bad += not ok
        print(("ok      " if ok else f"FAILED  ({code}) ") + item["name"])
    if bad:
        print(f"{bad} check(s) failed. The first fetch of a file can be slow; run again before worrying.")
        sys.exit(1)
    print("All checks passed.")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("command", nargs="?", default="setup", choices=["setup", "check"])
    p.add_argument("--url", default=os.getenv("NEXUS_URL", "http://ali-devops:8081"))
    p.add_argument("--user", default=os.getenv("NEXUS_USER", "admin"))
    p.add_argument("--apply", action="store_true", help="make changes (default: dry run)")
    a = p.parse_args()
    cfg = json.loads((HERE / "repos.json").read_text())
    password = os.getenv("NEXUS_PASSWORD") or getpass.getpass(f"Nexus password for {a.user}: ")
    nx = Nexus(a.url, a.user, password)
    setup(nx, cfg, a.apply) if a.command == "setup" else check(nx, cfg)


if __name__ == "__main__":
    main()

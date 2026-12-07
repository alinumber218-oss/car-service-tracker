#!/usr/bin/env python3
"""Create the Nexus repositories this project needs, then check them.

  python3 scripts/nexus/bootstrap.py setup           preview (changes nothing)
  python3 scripts/nexus/bootstrap.py setup --apply   create what is missing
  python3 scripts/nexus/bootstrap.py users           preview the build/publish users
  python3 scripts/nexus/bootstrap.py users --apply   create them (asks for passwords)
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

    def request(self, method, path, data=None, base=None, limit=None):
        """Return (status, text). HTTP errors are returned, not raised.

        The whole reply is read unless `limit` bytes are enough (the checks only
        need the status). Error replies are cut to 2000 bytes for display."""
        req = urllib.request.Request(
            (base or self.url) + path, method=method,
            data=None if data is None else json.dumps(data).encode(),
            headers={"Authorization": self.auth, "Content-Type": "application/json"})
        try:
            with self.opener.open(req, timeout=120) as res:
                return res.status, (res.read(limit) if limit else res.read()).decode(errors="replace")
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


ROLES = [
    {"id": "project-reader", "name": "Project reader",
     "description": "Read-only access for builds and the cluster",
     "privileges": ["nx-repository-view-*-*-browse", "nx-repository-view-*-*-read"], "roles": []},
    {"id": "project-publisher", "name": "Project publisher",
     "description": "Reads, and publishes images, charts and packages",
     "privileges": ["nx-repository-view-*-*-browse", "nx-repository-view-*-*-read",
                    "nx-repository-view-*-*-add", "nx-repository-view-*-*-edit"], "roles": []},
]
USERS = [("builder", "project-reader"), ("publisher", "project-publisher")]


def ask_password(user):
    """Password from NEXUS_<USER>_PASSWORD, or typed twice. Never printed."""
    given = os.getenv(f"NEXUS_{user.upper()}_PASSWORD")
    if given:
        return given
    while True:
        first = getpass.getpass(f"New password for Nexus user '{user}' (12+ characters): ")
        if len(first) < 12:
            print("Too short.")
        elif first != getpass.getpass("Again: "):
            print("They differ.")
        else:
            return first


def users(nx, apply):
    code, text = nx.request("GET", API + "/security/roles")
    if code != 200:
        sys.exit(f"Could not list roles: {code} {text[:300]}")
    have_roles = {r["id"] for r in json.loads(text)}
    failed = []
    for role in ROLES:
        if role["id"] in have_roles:
            print("exists  role " + role["id"])
            continue
        print(("create  " if apply else "would create  ") + "role " + role["id"])
        if apply:
            code, text = nx.request("POST", API + "/security/roles", role)
            if code not in (200, 201, 204):
                print(f"FAILED  role {role['id']}: {code} {text[:300]}")
                failed.append(role["id"])
    for name, role in USERS:
        code, text = nx.request("GET", API + "/security/users?userId=" + urllib.parse.quote(name))
        if code != 200:
            sys.exit(f"Could not look up user {name}: {code} {text[:300]}")
        if any(u["userId"] == name for u in json.loads(text)):
            print("exists  user " + name)
            continue
        print(("create  " if apply else "would create  ") + f"user {name} (role {role})")
        if apply:
            code, text = nx.request("POST", API + "/security/users", {
                "userId": name, "firstName": name.capitalize(), "lastName": "(service account)",
                "emailAddress": f"{name}@ali-devops.local", "password": ask_password(name),
                "status": "active", "roles": [role]})
            if code not in (200, 201, 204):
                print(f"FAILED  user {name}: {code} {text[:300]}")
                failed.append(name)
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
            code, _ = nx.request("GET", "/v2/", base=f"http://{host}:{docker['httpPort']}", limit=1)
            ok = code in (200, 401)  # 401 is the normal "log in first" answer
        else:
            code, _ = nx.request("GET", item["path"], limit=1)
            ok = code == 200
        bad += not ok
        print(("ok      " if ok else f"FAILED  ({code}) ") + item["name"])
    if bad:
        print(f"{bad} check(s) failed. The first fetch of a file can be slow; run again before worrying.")
        sys.exit(1)
    print("All checks passed.")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("command", nargs="?", default="setup", choices=["setup", "users", "check"])
    p.add_argument("--url", default=os.getenv("NEXUS_URL", "http://ali-devops:8081"))
    p.add_argument("--user", default=os.getenv("NEXUS_USER", "admin"))
    p.add_argument("--apply", action="store_true", help="make changes (default: dry run)")
    a = p.parse_args()
    cfg = json.loads((HERE / "repos.json").read_text())
    password = os.getenv("NEXUS_PASSWORD") or getpass.getpass(f"Nexus password for {a.user}: ")
    nx = Nexus(a.url, a.user, password)
    if a.command == "setup":
        setup(nx, cfg, a.apply)
    elif a.command == "users":
        users(nx, a.apply)
    else:
        check(nx, cfg)


if __name__ == "__main__":
    main()

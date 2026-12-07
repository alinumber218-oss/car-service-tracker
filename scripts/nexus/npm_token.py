#!/usr/bin/env python3
"""Get an npm token from Nexus for one user and save it for builds.

  python3 scripts/nexus/npm_token.py                 token for user 'builder'
  python3 scripts/nexus/npm_token.py --user publisher

Does what `npm login` does, without npm. Needs the NpmToken realm (the
`setup` command turns it on) and an existing Nexus user (`users` command).
The token goes to secrets/nexus_npm_token.txt, which Git ignores. It is
never printed. The password is asked for, or read from NEXUS_PASSWORD.
"""
import argparse, datetime, getpass, json, os, sys, urllib.error, urllib.parse, urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--url", default=os.getenv("NEXUS_URL", "http://ali-devops:8081"))
    p.add_argument("--user", default="builder")
    p.add_argument("--repo", default="npm-group", help="repository to log in to")
    p.add_argument("--out", default=str(ROOT / "secrets" / "nexus_npm_token.txt"))
    a = p.parse_args()

    password = os.getenv("NEXUS_PASSWORD") or getpass.getpass(f"Nexus password for {a.user}: ")
    body = {"_id": f"org.couchdb.user:{a.user}", "name": a.user, "password": password,
            "email": f"{a.user}@ali-devops.local", "type": "user", "roles": [],
            "date": datetime.datetime.now(datetime.timezone.utc).isoformat()}
    url = f"{a.url.rstrip('/')}/repository/{a.repo}/-/user/org.couchdb.user:{urllib.parse.quote(a.user)}"
    req = urllib.request.Request(url, method="PUT", data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        with opener.open(req, timeout=60) as res:
            reply = json.load(res)
    except urllib.error.HTTPError as err:
        sys.exit(f"Nexus said {err.code}. Wrong password, or the NpmToken realm is off "
                 f"(run: python3 scripts/nexus/bootstrap.py setup --apply).")
    except urllib.error.URLError as err:
        sys.exit(f"Cannot reach {a.url}: {err.reason}")

    token = reply.get("token")
    if not token:
        sys.exit("Nexus answered but gave no token. Is the NpmToken realm active?")
    out = Path(a.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.touch(mode=0o600)
    out.chmod(0o600)
    out.write_text(token)
    print(f"Saved the token to {out}")
    print('Use it in a shell with:  export NEXUS_NPM_TOKEN="$(cat secrets/nexus_npm_token.txt)"')


if __name__ == "__main__":
    main()

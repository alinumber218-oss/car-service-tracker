#!/usr/bin/env python3
"""Create labels, milestones, work items (issues), releases/tags and the wiki on GitHub.

Same plan (scripts/gitlab/plan.json) and same history ledger (docs/history/) as
the GitLab script. Standard library only (plus the git command for the wiki).
Dry run unless --apply is given. Safe to run again: existing items are skipped.

    export GITHUB_TOKEN=...      # fine-grained token: Issues, Contents, Metadata (and Administration not needed)
    python3 scripts/github/bootstrap.py setup   --repo alinumber218-oss/car-service-tracker [--apply]
    python3 scripts/github/bootstrap.py history --repo alinumber218-oss/car-service-tracker [--apply]
    python3 scripts/github/bootstrap.py wiki    --repo alinumber218-oss/car-service-tracker [--apply]
"""
import argparse, base64, getpass, json, os, shutil, subprocess, sys, tempfile
import urllib.error, urllib.parse, urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "history"))
import history as hist  # noqa: E402

PLAN = HERE.parent / "gitlab" / "plan.json"
WIKI = HERE.parent.parent / "docs" / "wiki"


class GitHub:
    def __init__(self, api, token):
        self.base, self.token = api.rstrip("/"), token

    def call(self, method, path, data=None, missing_ok=False):
        req = urllib.request.Request(
            self.base + path, method=method, data=None if data is None else json.dumps(data).encode(),
            headers={"Authorization": "Bearer " + self.token, "Accept": "application/vnd.github+json",
                     "X-GitHub-Api-Version": "2022-11-28", "Content-Type": "application/json",
                     "User-Agent": "car-service-tracker-bootstrap"})
        try:
            with urllib.request.urlopen(req, timeout=30) as res:
                body = res.read()
                return (json.loads(body) if body else None), res.headers
        except urllib.error.HTTPError as err:
            if err.code == 404 and missing_ok:
                return None, err.headers
            sys.exit(f"{method} {path} failed: {err.code} {err.read().decode()[:300]}")
        except urllib.error.URLError as err:
            sys.exit(f"Cannot reach {self.base}: {err.reason}")

    def list(self, path):
        items, url = [], f"{path}{'&' if '?' in path else '?'}per_page=100"
        while url:
            body, headers = self.call("GET", url)
            items += body
            nxt = [p for p in (headers.get("Link") or "").split(",") if 'rel="next"' in p]
            url = nxt[0].split("<")[1].split(">")[0].replace(self.base, "") if nxt else None
        return items


def wiki(a, token):
    """Push docs/wiki/*.md to the repository's wiki (a separate git repository)."""
    url = f"{a.web.rstrip('/')}/{a.repo}.wiki.git"
    auth = base64.b64encode(f"x-access-token:{token}".encode()).decode()
    git = ["git", "-c", f"http.extraheader=Authorization: Basic {auth}"]
    tmp = tempfile.mkdtemp(prefix="wiki-")
    try:
        clone = subprocess.run(git + ["clone", "--depth", "1", url, tmp + "/w"], capture_output=True, text=True)
        if clone.returncode:
            sys.exit("Cannot clone the wiki. Turn the wiki on (Settings > Features > Wikis) and create its first "
                     "page once in the web UI, then run this again.\n" + clone.stderr.strip()[-300:])
        w = Path(tmp) / "w"
        for f in sorted(WIKI.glob("*.md")):
            target = w / f.name
            if not target.exists() or target.read_text() != f.read_text() and f.stem in ("History", "Nexus"):
                print(("write   " if a.apply else "would write   ") + f.name)
                if a.apply:
                    shutil.copy(f, target)
        home = w / "Home.md"
        if home.exists() and "(History)" not in home.read_text():
            print(("write   " if a.apply else "would write   ") + "link to History in Home.md")
            if a.apply:
                home.write_text(home.read_text().rstrip() + "\n- [History](History)\n")
        if a.apply:
            subprocess.run(["git", "-C", str(w), "add", "-A"], check=True)
            if subprocess.run(["git", "-C", str(w), "diff", "--cached", "--quiet"]).returncode:
                subprocess.run(["git", "-C", str(w), "-c", "user.name=bootstrap", "-c", "user.email=bootstrap@localhost",
                                "commit", "-q", "-m", "Update wiki from docs/wiki"], check=True)
                subprocess.run(git + ["-C", str(w), "push", "-q"], check=True)
                print("pushed wiki")
            else:
                print("wiki already up to date")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("command", choices=["setup", "history", "wiki"])
    p.add_argument("--repo", default=os.getenv("GITHUB_REPO", "alinumber218-oss/car-service-tracker"))
    p.add_argument("--api", default="https://api.github.com")
    p.add_argument("--web", default="https://github.com")
    p.add_argument("--apply", action="store_true", help="make changes (default: dry run)")
    p.add_argument("--ref-override", help="history: use this branch or commit for every new release")
    a = p.parse_args()

    plan = json.loads(PLAN.read_text())
    token = os.getenv("GITHUB_TOKEN") or getpass.getpass("GitHub token: ")
    if a.command == "wiki":
        return wiki(a, token)

    gh = GitHub(a.api, token)
    base = f"/repos/{a.repo}"
    gh.call("GET", base)  # fails early with a clear message if the repo or token is wrong

    def do(label, method, url, data):
        print(("create  " if a.apply else "would create  ") + label)
        return gh.call(method, url, data)[0] if a.apply else {}

    labels = {x["name"] for x in gh.list(base + "/labels")}
    for item in plan["labels"]:
        if item["name"] not in labels:
            do("label " + item["name"], "POST", base + "/labels",
               {"name": item["name"], "color": item["color"].lstrip("#"), "description": item["description"]})

    miles = {m["title"]: m for m in gh.list(base + "/milestones?state=all")}
    for item in plan["milestones"]:
        if item["title"] not in miles:
            miles[item["title"]] = do("milestone " + item["title"], "POST", base + "/milestones",
                                      {"title": item["title"], "description": item["description"]})

    # /issues also returns pull requests; those carry a 'pull_request' key.
    issues = {}
    for i in gh.list(base + "/issues?state=all"):
        if "pull_request" not in i:
            issues.setdefault(i["title"], i)
    for item in plan["issues"]:
        if item["title"] not in issues:
            issues[item["title"]] = do("work item " + item["title"], "POST", base + "/issues", {
                "title": item["title"], "labels": item["labels"],
                "milestone": miles[item["milestone"]].get("number"),
                "body": "\n".join(f"- [ ] {t}" for t in item["tasks"])})

    if a.command == "setup":
        print("Done." if a.apply else "Dry run only. Add --apply to make these changes.")
        return

    data = hist.load()
    state = hist.issue_state(data)
    for e in data["entries"]:
        issue = issues.get(e.get("issue") or "")
        if not issue or not issue.get("number"):
            if e.get("issue"):
                print(f"skip    {e['id']}: work item not found ({e['issue']}) - run 'setup' first")
            continue
        comments = gh.list(f"{base}/issues/{issue['number']}/comments")
        if any(hist.marker(e) in c["body"] for c in comments):
            print(f"exists  comment {e['id']} on #{issue['number']}")
            continue
        do(f"comment {e['id']} on #{issue['number']} {issue['title']}", "POST",
           f"{base}/issues/{issue['number']}/comments", {"body": hist.marker(e) + "\n" + hist.entry_markdown(e, 3)})

    closed = {t for t, i in issues.items() if i.get("state") == "closed"}
    for title, done in state.items():
        issue = issues.get(title)
        if issue and issue.get("number") and done and title not in closed:
            do(f"close #{issue['number']} {title}", "PATCH", f"{base}/issues/{issue['number']}",
               {"state": "closed", "state_reason": "completed"})
            closed.add(title)

    finished = set()
    for title, m in miles.items():
        wanted = [i["title"] for i in plan["issues"] if i["milestone"] == title]
        if wanted and all(t in closed for t in wanted):
            finished.add(title)
            if m.get("state") != "closed" and m.get("number"):
                do(f"close milestone {title}", "PATCH", f"{base}/milestones/{m['number']}", {"state": "closed"})

    for r in data["releases"]:
        if r["milestone"] not in finished:
            print(f"wait    release {r['tag']}: milestone '{r['milestone']}' still has open work items")
        elif gh.call("GET", f"{base}/releases/tags/{r['tag']}", missing_ok=True)[0]:
            print(f"exists  release {r['tag']}")
        else:
            do(f"tag and release {r['tag']} from {a.ref_override or r['ref']}", "POST", base + "/releases",
               {"tag_name": r["tag"], "target_commitish": a.ref_override or r["ref"],
                "name": f"{r['tag']} {r['title']}", "prerelease": r["prerelease"],
                "body": r["note"] + "\n\n" + hist.release_notes(data, r["milestone"])})

    print("Done. Run the 'wiki' command to publish docs/wiki." if a.apply else "Dry run only. Add --apply to make these changes.")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Create the GitLab project, labels, milestones, work items, wiki and releases.

Standard library only. Dry run unless --apply is given. Safe to run again:
existing items are skipped.
"""
import argparse, getpass, json, os, sys, urllib.error, urllib.parse, urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "history"))
import history as hist  # noqa: E402  (the project ledger, see docs/history/)
WIKI = HERE.parent.parent / "docs" / "wiki"


class GitLab:
    def __init__(self, url, token):
        self.base = url.rstrip("/") + "/api/v4"
        self.token = token

    def call(self, method, path, data=None, missing_ok=False):
        req = urllib.request.Request(
            self.base + path, method=method,
            data=None if data is None else json.dumps(data).encode(),
            headers={"PRIVATE-TOKEN": self.token, "Content-Type": "application/json"})
        # No proxy: the server is on the local network.
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        try:
            with opener.open(req, timeout=30) as res:
                return json.load(res), res.headers
        except urllib.error.HTTPError as err:
            if err.code == 404 and missing_ok:
                return None, err.headers
            sys.exit(f"{method} {path} failed: {err.code} {err.read().decode()[:300]}")
        except urllib.error.URLError as err:
            sys.exit(f"Cannot reach {self.base}: {err.reason}")

    def list(self, path):
        items, page = [], "1"
        while page:
            sep = "&" if "?" in path else "?"
            body, headers = self.call("GET", f"{path}{sep}per_page=100&page={page}")
            items += body
            page = headers.get("X-Next-Page")
        return items


def run_history(gl, a, project, plan, do):
    """Copy the ledger (docs/history/ledger.json) into GitLab.

    - one comment per ledger entry on its work item (skipped if already there)
    - closes a work item once every ledger entry that names it is done
    - closes a milestone once all its work items are closed
    - tags and releases a closed milestone, with the entries as release notes
    - creates/updates the wiki page History and links it from Home
    """
    data = hist.load()
    base = f"/projects/{project['id']}"
    issues = {}
    for i in gl.list(base + "/issues?scope=all&state=all"):
        issues.setdefault(i["title"], i)
    state = hist.issue_state(data)

    for e in data["entries"]:
        issue = issues.get(e.get("issue") or "")
        if not issue:
            if e.get("issue"):
                print(f"skip    {e['id']}: work item not found ({e['issue']}) - run 'setup' first")
            continue
        notes = gl.list(f"{base}/issues/{issue['iid']}/notes")
        if any(hist.marker(e) in n["body"] for n in notes):
            print(f"exists  comment {e['id']} on #{issue['iid']}")
            continue
        do(f"comment {e['id']} on #{issue['iid']} {issue['title']}", "POST",
           f"{base}/issues/{issue['iid']}/notes", {"body": hist.marker(e) + "\n" + hist.entry_markdown(e, 3)})

    closed = {t for t, i in issues.items() if i["state"] == "closed"}
    for title, done in state.items():
        issue = issues.get(title)
        if issue and done and title not in closed:
            do(f"close #{issue['iid']} {title}", "PUT", f"{base}/issues/{issue['iid']}", {"state_event": "close"})
            closed.add(title)

    miles = {m["title"]: m for m in gl.list(base + "/milestones?state=all")}
    finished = set()
    for title, m in miles.items():
        wanted = [i["title"] for i in plan["issues"] if i["milestone"] == title]
        if wanted and all(t in closed for t in wanted):
            finished.add(title)
            if m["state"] != "closed":
                do(f"close milestone {title}", "PUT", f"{base}/milestones/{m['id']}", {"state_event": "close"})

    have = {r["tag_name"] for r in gl.list(base + "/releases")}
    for r in data["releases"]:
        if r["milestone"] not in finished:
            print(f"wait    release {r['tag']}: milestone '{r['milestone']}' still has open work items")
        elif r["tag"] in have:
            print(f"exists  release {r['tag']}")
        else:
            do(f"tag and release {r['tag']} from {a.ref_override or r['ref']}", "POST", base + "/releases",
               {"tag_name": r["tag"], "ref": a.ref_override or r["ref"], "name": f"{r['tag']} {r['title']}",
                "description": r["note"] + "\n\n" + hist.release_notes(data, r["milestone"]),
                "milestones": [r["milestone"]]})

    pages = {w["slug"].lower(): w for w in gl.list(base + "/wikis")}
    body = (hist.ROOT / "docs" / "wiki" / "History.md").read_text()
    if "history" in pages:
        do("update wiki page History", "PUT", base + "/wikis/History",
           {"title": "History", "content": body, "format": "markdown"})
    else:
        do("wiki page History", "POST", base + "/wikis", {"title": "History", "content": body, "format": "markdown"})
    home = pages.get("home")
    if home:
        text = gl.call("GET", base + "/wikis/home")[0]["content"]
        if "(History)" not in text:
            do("link History from wiki Home", "PUT", base + "/wikis/home",
               {"title": "Home", "content": text.rstrip() + "\n- [History](History)\n", "format": "markdown"})

    print("Done." if a.apply else "Dry run only. Add --apply to make these changes.")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("command", choices=["setup", "release", "history"])
    p.add_argument("--url", default=os.getenv("GITLAB_URL", "http://ali-devops:8080"))
    p.add_argument("--project", default="car-service-tracker",
                   help="'name' in your own namespace, or 'group/name' (group must exist)")
    p.add_argument("--apply", action="store_true", help="make changes (default: dry run)")
    p.add_argument("--milestone", help="release: milestone title, e.g. '01 GitLab planning'")
    p.add_argument("--ref", default="main", help="release: branch or commit to tag")
    p.add_argument("--ref-override", help="history: use this ref for every new release instead of the ledger's")
    a = p.parse_args()

    plan = json.loads((HERE / "plan.json").read_text())
    token = os.getenv("GITLAB_TOKEN") or getpass.getpass("GitLab token (api scope): ")
    gl = GitLab(a.url, token)
    me, _ = gl.call("GET", "/user")
    path = a.project if "/" in a.project else f"{me['username']}/{a.project}"
    project, _ = gl.call("GET", "/projects/" + urllib.parse.quote(path, safe=""), missing_ok=True)

    def do(label, method, url, data):
        print(("create  " if a.apply else "would create  ") + label)
        return gl.call(method, url, data)[0] if a.apply else {}

    if a.command == "history":
        if not project:
            sys.exit("Run 'setup' first: the project does not exist.")
        run_history(gl, a, project, plan, do)
        return

    if a.command == "release":
        wanted = next((m for m in plan["milestones"] if m["title"] == a.milestone), None)
        if not wanted or not project:
            sys.exit("Run 'setup' first and pass an exact --milestone title from plan.json.")
        base = f"/projects/{project['id']}"
        if any(r["tag_name"] == wanted["tag"] for r in gl.list(base + "/releases")):
            print("exists  release " + wanted["tag"])
            return
        do(f"tag and release {wanted['tag']} from {a.ref}", "POST", base + "/releases",
           {"tag_name": wanted["tag"], "ref": a.ref, "name": f"{wanted['tag']} {wanted['title']}",
            "description": wanted["description"], "milestones": [wanted["title"]]})
        return

    if not project:
        parts = path.split("/")
        data = {"name": parts[-1], "path": parts[-1], "visibility": "private"}
        if "/" in a.project:
            ns, _ = gl.call("GET", "/namespaces/" + urllib.parse.quote("/".join(parts[:-1]), safe=""))
            data["namespace_id"] = ns["id"]
        project = do(f"project {path}", "POST", "/projects", data)
    else:
        print("exists  project " + path)

    # In a dry run a new project has no id yet, so nothing exists inside it.
    pid = project.get("id")
    base = f"/projects/{pid}"
    existing = lambda url: gl.list(base + url) if pid else []

    labels = {x["name"] for x in existing("/labels")}
    for item in plan["labels"]:
        if item["name"] not in labels:
            do("label " + item["name"], "POST", base + "/labels", item)

    miles = {x["title"]: x["id"] for x in existing("/milestones")}
    for item in plan["milestones"]:
        if item["title"] not in miles:
            made = do("milestone " + item["title"], "POST", base + "/milestones",
                      {"title": item["title"], "description": item["description"]})
            miles[item["title"]] = made.get("id")

    issues = {x["title"] for x in existing("/issues?scope=all")}
    for item in plan["issues"]:
        if item["title"] not in issues:
            do("work item " + item["title"], "POST", base + "/issues", {
                "title": item["title"], "labels": ",".join(item["labels"]),
                "milestone_id": miles.get(item["milestone"]),
                "description": "\n".join(f"- [ ] {t}" for t in item["tasks"])})

    pages = {x["slug"].lower() for x in existing("/wikis")}
    for file in sorted(WIKI.glob("*.md")):
        if file.stem.lower() not in pages:
            do("wiki page " + file.stem, "POST", base + "/wikis",
               {"title": file.stem, "content": file.read_text(), "format": "markdown"})

    print("Done." if a.apply else "Dry run only. Add --apply to make these changes.")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Project history: one ledger (docs/history/ledger.json), several readable views.

    history.py render            rewrite CHANGELOG.md, COMMANDS.md, steps/*.md and docs/wiki/History.md
    history.py add --step 03 --milestone "03 Code fixes and tests" --type bug \
        --title "..." --summary "..." --issue "work item title" --done \
        --cmd "you|npm test|what it proves" --file path --problem "..." --result "..."
    history.py check             fail if a generated file is out of date (use in CI)

Standard library only. Every change to the project gets an entry, with the
commands that were run, so the history survives outside chat.
"""
import argparse, json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HIST = ROOT / "docs" / "history"
LEDGER = HIST / "ledger.json"
TYPES = {"feature": "Added", "bug": "Fixed", "chore": "Changed", "docs": "Documentation", "test": "Tests"}
STEP_NAMES = {}


def load():
    return json.loads(LEDGER.read_text())


def marker(entry):
    """Hidden text in a comment, so a sync script can tell it was already posted."""
    return f"<!-- ledger:{entry['id']} -->"


def entry_markdown(e, heading=3):
    h = "#" * heading
    out = [f"{h} {e['id']} {e['title']}", "",
           f"*{e['date']} · {TYPES.get(e['type'], e['type'])} · milestone {e['milestone']}"
           + (f" · work item: {e['issue']}" if e.get("issue") else "") + "*", "",
           e["summary"], "", f"**Why:** {e['why']}", ""]
    if e.get("files"):
        out += ["**Files**", ""] + [f"- `{f}`" for f in e["files"]] + [""]
    if e.get("commands"):
        out += ["**Commands**", ""]
        for c in e["commands"]:
            who = "you ran" if c["who"] == "you" else "I ran (sandbox)"
            out += [f"{who}: {c.get('note', '')}", "", "```", c["cmd"], "```", ""]
    if e.get("problems"):
        out += ["**Problems and fixes**", ""] + [f"- {p}" for p in e["problems"]] + [""]
    out += [f"**Result:** {e['result']}", ""]
    return "\n".join(out)


def by_step(data):
    steps = {}
    for e in data["entries"]:
        steps.setdefault(e["step"], []).append(e)
    return dict(sorted(steps.items()))


def render_changelog(data):
    out = ["# Changelog", "", "Generated from `docs/history/ledger.json` by `scripts/history/history.py render`. Do not edit by hand.", ""]
    rel = {r["milestone"]: r for r in data["releases"]}
    for step, items in reversed(list(by_step(data).items())):
        ms = items[0]["milestone"]
        r = rel.get(ms)
        out += [f"## {ms}" + (f" - {r['tag']}" if r else " - in progress"), ""]
        groups = {}
        for e in items:
            groups.setdefault(TYPES.get(e["type"], e["type"]), []).append(e)
        for g, es in groups.items():
            out += [f"### {g}", ""] + [f"- **{e['id']}** {e['title']}: {e['result']}" for e in es] + [""]
    return "\n".join(out)


def render_commands(data):
    out = ["# Commands", "", "Every command from the ledger, in order. 'you' means it must be run on your machine; 'me' means it was run in my sandbox.", ""]
    for e in data["entries"]:
        if not e.get("commands"):
            continue
        out += [f"## {e['id']} {e['title']}", ""]
        for c in e["commands"]:
            out += [f"- ({c['who']}) {c.get('note', '')}", "", "  ```", "  " + c["cmd"], "  ```", ""]
    return "\n".join(out)


def render_step(step, items):
    out = [f"# Step {step}: {items[0]['milestone'][3:]}", "", "Generated from the ledger. Do not edit by hand.", ""]
    out += [entry_markdown(e, 2) for e in items]
    return "\n".join(out)


def render_wiki(data):
    rel = {r["milestone"]: r for r in data["releases"]}
    out = ["# History", "", "What changed, why, and which commands were run. The full text is in `docs/history/` in the repository.", ""]
    for step, items in reversed(list(by_step(data).items())):
        ms = items[0]["milestone"]
        r = rel.get(ms)
        out += [f"## {ms}" + (f" ({r['tag']})" if r else " (in progress)"), ""]
        out += [entry_markdown(e, 3) for e in items]
    return "\n".join(out)


def release_notes(data, milestone):
    """Markdown body for a release: every ledger entry of that milestone."""
    items = [e for e in data["entries"] if e["milestone"] == milestone]
    return "\n".join(entry_markdown(e, 3) for e in items)


def issue_state(data):
    """{work item title: True when every entry that names it is done}."""
    state = {}
    for e in data["entries"]:
        if e.get("issue"):
            state[e["issue"]] = state.get(e["issue"], True) and bool(e.get("done"))
    return state


def outputs(data):
    files = {HIST / "CHANGELOG.md": render_changelog(data), HIST / "COMMANDS.md": render_commands(data),
             ROOT / "docs" / "wiki" / "History.md": render_wiki(data)}
    for step, items in by_step(data).items():
        files[HIST / "steps" / f"{step}.md"] = render_step(step, items)
    return {p: t.rstrip() + "\n" for p, t in files.items()}


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("command", choices=["render", "add", "check"])
    p.add_argument("--step"); p.add_argument("--milestone"); p.add_argument("--type", choices=sorted(TYPES))
    p.add_argument("--title"); p.add_argument("--summary"); p.add_argument("--why", default="")
    p.add_argument("--issue"); p.add_argument("--done", action="store_true")
    p.add_argument("--date"); p.add_argument("--result", default="")
    p.add_argument("--cmd", action="append", default=[], help="'you|command|note' or 'me|command|note'")
    p.add_argument("--file", action="append", default=[]); p.add_argument("--problem", action="append", default=[])
    a = p.parse_args()
    data = load()

    if a.command == "add":
        need = [k for k in ("step", "milestone", "type", "title", "summary") if not getattr(a, k)]
        if need:
            sys.exit("add needs: " + ", ".join("--" + k for k in need))
        n = sum(1 for e in data["entries"] if e["step"] == a.step) + 1
        from datetime import date
        cmds = []
        for c in a.cmd:
            who, cmd, *note = c.split("|", 2)
            cmds.append({"who": who, "cmd": cmd, "note": note[0] if note else ""})
        data["entries"].append({"id": f"S{a.step}-{n:02d}", "date": a.date or date.today().isoformat(),
                                "step": a.step, "milestone": a.milestone, "type": a.type, "issue": a.issue,
                                "done": a.done, "title": a.title, "summary": a.summary, "why": a.why,
                                "files": a.file, "commands": cmds, "problems": a.problem, "result": a.result})
        LEDGER.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
        print("added", data["entries"][-1]["id"])

    stale = []
    for path, text in outputs(data).items():
        if a.command == "check":
            if not path.exists() or path.read_text() != text:
                stale.append(str(path.relative_to(ROOT)))
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
            print("wrote", path.relative_to(ROOT))
    if stale:
        sys.exit("Out of date (run: python3 scripts/history/history.py render):\n  " + "\n  ".join(stale))


if __name__ == "__main__":
    main()

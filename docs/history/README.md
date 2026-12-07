# Project history

Every change to this project is written down here, with the commands that were
run, so nothing depends on a chat. The same text is copied into GitLab and GitHub.

## Where things live

| What | Where |
|---|---|
| Source of truth | `docs/history/ledger.json` (one entry per change) |
| Readable history | `docs/history/CHANGELOG.md`, `COMMANDS.md`, `steps/NN.md` (generated) |
| Wiki page | `docs/wiki/History.md` (generated) |
| Work item comments, closing, milestones, releases, tags | created from the ledger by the sync scripts |

Never edit the generated files; edit the ledger (or use `history.py add`).

## The routine, for every change

1. Do the work on a branch named `<issue-number>-short-name`.
2. Record it:

       python3 scripts/history/history.py add --step 03 \
         --milestone "03 Code fixes and tests" --type bug \
         --title "Short title" --summary "What changed" --why "Why" \
         --issue "Exact work item title" --done \
         --file path/changed --cmd "you|npm test|proves it works" \
         --problem "What went wrong and how it was fixed" --result "What you can now see"

   `--cmd` is `who|command|note`; `who` is `you` (run on your machine) or `me`
   (run in my sandbox). Leave out `--done` if the work item stays open.
3. Preview, then copy to both servers:

       GITLAB_TOKEN=... GITHUB_TOKEN=... ./scripts/history/sync.sh
       GITLAB_TOKEN=... GITHUB_TOKEN=... ./scripts/history/sync.sh --apply

4. Commit the ledger and the generated files together with the change.

## What the sync does

- One comment per entry on its work item (never twice; each carries a hidden id).
- Closes a work item when every entry that names it is done.
- Closes a milestone when all its work items are closed.
- Tags and releases a closed milestone (tag and ref from `releases` in the ledger).
- Updates the wiki page History and links it from Home.

It never deletes or edits anything you wrote by hand. Run it as often as you like.

## Notes
- Add a release to the ledger's `releases` list when a milestone has a tag to give it.
- v0.2.0 shares a commit with step 3a, because step 2 was delivered as zip files.
- GitHub: the repository is public, so issues, comments and the wiki are public.
  Make it private first if the history should not be.
- GitLab and GitHub tokens are read from the environment and never stored.
- `history.py check` fails when the generated files are out of date; add it to
  the pipeline in step 4.

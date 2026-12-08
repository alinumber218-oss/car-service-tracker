# GitHub project setup

Same plan and history as GitLab (`scripts/gitlab/plan.json`, `docs/history/ledger.json`).

1. Create a fine-grained token (github.com > Settings > Developer settings) for this
   repository only, with Read and write on **Issues**, **Contents** and **Metadata**.
   For the wiki, Contents write is enough. Set a short expiry.
2. Turn the wiki on (repository Settings > Features > Wikis) and save one page
   in the web UI, so the wiki repository exists.
3. Preview, then apply:

       export GITHUB_TOKEN=...
       python3 scripts/github/bootstrap.py setup   --apply    # labels, milestones, issues
       python3 scripts/github/bootstrap.py history --apply    # comments, closing, releases and tags
       python3 scripts/github/bootstrap.py wiki    --apply    # docs/wiki to the wiki

   Without `--apply` each command only prints what it would do.
4. The release step needs the tag's commit to exist on GitHub first: push the
   branch before running `history`. Use `--ref-override <commit>` if `b1b3ade`
   (v0.1.0) is not on GitHub.

Running a command again skips what exists. Nothing is deleted or overwritten
except the wiki pages History and Nexus, which are generated.

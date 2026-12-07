# Step 1: GitLab planning

Run these on the Mac, from the project root. Needs Python 3 only.

1. Check the server answers: `curl -I http://ali-devops:8080`
   If the name does not resolve, add the VM's IP to `/etc/hosts` as `ali-devops`.
2. In GitLab, create a personal access token with the `api` scope and a short expiry.
3. Preview, then apply:

       python3 scripts/gitlab/bootstrap.py setup
       python3 scripts/gitlab/bootstrap.py setup --apply

   The script asks for the token and does not store it.
   For a group project add `--project my-group/car-service-tracker`.
4. Push the code (replace USER). Check first that no real token is in `secrets/`.

       git init -b main
       git add .
       git status
       git commit -m "chore: initial import"
       git remote add origin http://ali-devops:8080/USER/car-service-tracker.git
       git push -u origin main

   If the folder is already a Git repository, skip `git init` and use
   `git remote add gitlab ...` and `git push -u gitlab main`.
5. After checking the board and wiki, close the work item and milestone, then:

       python3 scripts/gitlab/bootstrap.py release --milestone "01 GitLab planning" --apply

## History (after every step)
The command `history` copies `docs/history/ledger.json` into GitLab: a comment per
change on its work item, closes finished work items and milestones, creates the
tags and releases, and updates the wiki page History.

    python3 scripts/gitlab/bootstrap.py setup   --project mygroup/car-service --apply
    python3 scripts/gitlab/bootstrap.py history --project mygroup/car-service
    python3 scripts/gitlab/bootstrap.py history --project mygroup/car-service --apply

Push the code first; a release needs its commit on the server. See `docs/history/README.md`.

## Notes
- Running `setup` again skips existing items. It never overwrites edited wiki pages.
- Items are matched by name, so renaming one makes the script create it again.
- Labels use `::` names. Exclusive scoped labels need a paid GitLab tier.
- Port 8080 is plain HTTP, so the token is not encrypted on the network.
  Revoke it when finished; TLS is worth adding later.
- The existing `.gitlab-ci.yml` still has known faults. Pipelines may fail or
  stay pending until step 4.

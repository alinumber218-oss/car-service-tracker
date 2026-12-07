# History and sync package

Unzip over the repo root (after the step 3a zip). Or, with git: `git am step3a-commits.patch`
applies both commits (step 3a and this one) on your current branch (use a new branch).

Then, in order:

    python3 scripts/history/history.py check                       # files are up to date
    git checkout -b step3a-fixes-tests && git add -A && git commit  # only if you did not use git am
    git push localorigin step3a-fixes-tests                         # GitLab
    git push origin step3a-fixes-tests                              # GitHub

Merge the branch to main on GitLab (merge request), push main to both, then:

    export GITLAB_TOKEN=...   GITHUB_TOKEN=...
    ./scripts/history/sync.sh            # preview, changes nothing
    ./scripts/history/sync.sh --apply

v0.1.0 tags commit b1b3ade; v0.2.0 tags main. Pass --ref-override if you need other
commits. See docs/history/README.md.

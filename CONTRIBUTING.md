# Contributing

This is a small monorepo run by one person on a home lab, so the rules are short. They exist so that a change
can always be understood, repeated and undone.

## Where things live

| What | Where |
|---|---|
| Services | `services/auth-service`, `services/vehicle-service`, `services/service-log-service` (Express, PostgreSQL), `libs/shared-types` |
| Database migrations | `services/<service>/db/changelog/` (Liquibase, see docs/LIQUIBASE.md) |
| Charts and per-environment values | `charts/`, `deploy/` (see docs/HELM.md, docs/ENVIRONMENTS.md) |
| Pipeline | `.gitlab-ci.yml` and `scripts/ci/` (see docs/CI_CD.md) |
| Plan, history, roadmap | `scripts/gitlab/plan.json`, `docs/history/`, `docs/ROADMAP.md` |

## Workflow

1. Work on a branch, open a merge request into `main`. `main` is protected; a merge to `main` deploys to staging
   automatically, and production is a manual job.
2. Run the checks before you push:
   ```
   npm test --workspace=auth-service --workspace=vehicle-service --workspace=service-log-service
   ./scripts/helm/check.sh            # if you touched charts/ or deploy/
   ```
3. The pipeline must be green. Scan findings are fixed, not ignored. The only exceptions are dated entries in
   `.trivyignore` (`CVE-... exp:YYYY-MM-DD`) with a comment saying what removes them.
4. After a deploy, run `./scripts/helm/smoke-test.sh staging` (and `production` after a production deploy).

## Commit messages

One line, imperative, with an optional prefix: `feat:`, `fix:`, `ci:`, `docs:`, `chore:`, `test:`, `deploy:`.
Example: `fix: always pass the image tag as a string`.

## Record what you did

Every meaningful change gets an entry in the history ledger, so the changelog, the GitLab work items and the wiki
stay true:

```
python3 scripts/history/history.py add --step 07 --milestone "07 Service split and login" --type feature \
  --date 2026-12-30 --title "..." --summary "..." --why "..." --issue "<work item title>" --done \
  --file path/to/file --cmd "you|command|what it showed" --problem "..." --result "..."
```

Then `git add -A`, commit, push, and `./scripts/history/sync.sh --apply`. Add a line to the root `CHANGELOG.md`
under `[Unreleased]` for anything a user or operator would notice. Never edit `docs/history/CHANGELOG.md` by hand:
it is generated.

## Database changes (Liquibase)

- Add a new file `NNN-description.sql` to the service's changelog folder, starting with `--liquibase formatted sql`
  and `--changeset car-tracker:<unique-id>`, and list it in that folder's `changelog.xml`.
- **Never edit a changeset that has been applied anywhere.** Liquibase refuses it. Write a new changeset instead.
- Make changes safe to roll forward: add columns and tables first, deploy code that uses them, remove old ones in a
  later release.
- Prove it with `./scripts/liquibase/test.sh` before you push.

## Charts and deploys

- A chart version is uploaded to Nexus once. If you change anything in `charts/<name>/`, raise `version` in its
  `Chart.yaml`.
- Image tags are commit ids and are always passed with `--set-string` (an id made only of digits looks like a
  number to Helm).
- Infrastructure (`car-infra`), the Vault sync and the Gateways are installed by hand, not by the pipeline.

## Secrets

- No secret, token, key or password goes into Git, a commit message, a log, a chat message or an issue.
  Secrets live in Vault (`docs/VAULT.md`) and reach pods through the Vault Secrets Operator.
- Read passwords in the shell with `read -s`, and `unset` tokens when you are done with them.
- `init.json` (Vault's unseal keys and root token) stays outside the repository, with a copy kept elsewhere.

## Feature flags

A feature flag lets unfinished work be deployed (dark) to staging while production does not run it. Use one when a
change cannot be finished in a single merge request, or when it should be tried on staging first. Do **not** use
one for a small change you can simply merge, or for settings that are really configuration (use `config:`).

How it works:

- Declare flags per environment in the Helm values, in `deploy/<service>/values-<environment>.yaml`:
  ```yaml
  features:
    attachments: true      # staging
  ```
  Anything not listed is **off**. The chart turns each entry into `FEATURE_<NAME>` (`FEATURE_ATTACHMENTS=true`).
- In code, ask the service's helper and keep the old behaviour in the `else` branch:
  ```ts
  import { isEnabled } from './features';
  if (isEnabled('attachments')) { /* new behaviour */ }
  ```
- Flags are read when the pod starts. Changing one is a deploy.
- Each flag has an owner and a removal date. When the feature is on everywhere, delete the flag and the dead branch in
  the next merge request, and delete the values entries. A flag that nobody removes is a bug.
- Database changes are never behind a flag: a migration runs everywhere, so make it backward compatible (see above).

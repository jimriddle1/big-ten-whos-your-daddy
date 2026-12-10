# Big Ten Standings Sync

Fetches current Big Ten men's basketball conference standings (rank, team,
conference wins/losses) from ESPN's public API and writes them into a Google
Sheet. Triggered daily at 4am (America/New_York) by an external cron service
calling the GitHub Actions API — no servers or cluster required. The script
itself no-ops outside November–March, so it's safe to ping it year-round.

## 1. Create a Google Cloud service account

A service account is a robot identity your script authenticates as — no
human login or OAuth flow needed for a daily cron job.

1. Go to https://console.cloud.google.com/ and create a project (or pick an
   existing one).
2. In **APIs & Services > Library**, search for **Google Sheets API** and
   click **Enable**.
3. In **APIs & Services > Credentials**, click **Create Credentials >
   Service account**. Give it any name, e.g. `big-ten-standings-sync`. You
   don't need to grant it any project-level IAM roles — skip that step.
4. Open the new service account, go to the **Keys** tab, click **Add Key >
   Create new key > JSON**. This downloads a `.json` file — keep it safe,
   it's a credential. Do not commit it to git.
5. Note the service account's email address, shown on its details page
   (looks like `big-ten-standings-sync@your-project.iam.gserviceaccount.com`).

## 2. Create the sheet and share it with the service account

1. Create a new Google Sheet (or use an existing one).
2. Click **Share**, paste in the service account email from step 1.5, and
   give it **Editor** access. This is the only way the service account can
   see or write to the sheet — service accounts have no access by default.
3. Copy the spreadsheet ID out of the URL:
   `https://docs.google.com/spreadsheets/d/SPREADSHEET_ID_IS_HERE/edit`
4. Make sure a tab literally named `Standings` exists in the sheet (or set
   `SHEET_NAME` to whatever tab name you want to use — see below).

## 3. Run it locally to verify

```bash
cd big_ten_standings
eval "$(rbenv init -)"
bundle install
export SPREADSHEET_ID="your-spreadsheet-id"
export GOOGLE_APPLICATION_CREDENTIALS="$(pwd)/service-account-key.json"
bundle exec ruby standings_sync.rb
```

You should see rank/team/conference win-loss rows appear in the `Standings`
tab.

## 4. Create a GitHub repo and push this code

```bash
cd big_ten_standings
git init
git add .
git commit -m "Initial commit: Big Ten standings sync"
```

`service-account-key.json` is already excluded via `.gitignore`, so your
credential never gets committed. Then create the repo and push — either on
github.com (New repository, then follow its "push an existing repo" steps),
or with the `gh` CLI if you install it:

```bash
gh repo create big-ten-standings --private --source=. --push
```

## 5. Add the two repo secrets

In the GitHub repo: **Settings > Secrets and variables > Actions > New
repository secret**. Add:

- `SPREADSHEET_ID` — your spreadsheet ID (same value as the env var above).
- `GOOGLE_APPLICATION_CREDENTIALS_JSON` — paste the *entire contents* of
  `service-account-key.json` as the secret value.

## 6. Why this isn't a GitHub Actions `schedule:` trigger

It used to be. GitHub's built-in `schedule:` event has no timing SLA and
was observed firing 8–13+ hours late on nearly every run (it's deprioritized
under platform load — not an ESPN data-lag issue, confirmed by the data
always being fresh whenever the job did eventually run). So the workflow
now only listens for `workflow_dispatch`, and something external has to
call that on a schedule instead.

The script itself guards the season (skips cleanly outside Nov–Mar unless
`FORCE_RUN=true`), so whatever pings it can just fire every day without
knowing about basketball season at all.

## 7. Wire up an external daily trigger

1. Create a GitHub **fine-grained personal access token**: Settings (your
   profile, not the repo) > Developer settings > Personal access tokens >
   Fine-grained tokens > Generate new token. Scope it to **only this
   repository**, and under permissions grant **Actions: Read and write**
   only — nothing else. Set an expiration (e.g. 1 year) and note you'll
   need to rotate it before then.
2. Sign up free at a service like [cron-job.org](https://cron-job.org) and
   create a job:
   - **URL**: `https://api.github.com/repos/jimriddle1/big-ten-whos-your-daddy/actions/workflows/standings-sync.yml/dispatches`
   - **Method**: POST
   - **Headers**: `Authorization: Bearer <your token>`, `Accept:
     application/vnd.github+json`, `Content-Type: application/json`
   - **Body**: `{"ref":"main"}`
   - **Schedule**: daily at 4:00 AM, timezone America/New_York
3. Use the service's "test run" / "run now" feature, then check the
   **Actions** tab on GitHub for a new run triggered by `workflow_dispatch`.

## 8. Test it on demand yourself

Trigger it manually from the **Actions** tab on GitHub (select "Sync Big
Ten Standings" > **Run workflow** — check "force" if testing outside
season), or:

```bash
gh workflow run standings-sync.yml -f force=true
gh run watch
```

## If you later get a real Kubernetes cluster

`Dockerfile` and `k8s/cronjob.yaml` are still here for that case — they
containerize the same script as a K8s CronJob instead. Not needed for the
GitHub Actions path above.

## Notes

- Only conference wins/losses are written (the standard "Big Ten
  standings" column), not overall season record — sorted by ESPN's
  playoff-seed ordering, which matches the conference standings order.
- The season year is computed automatically from today's date, so this
  keeps working next season without code changes.

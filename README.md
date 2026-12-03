# Big Ten Standings Sync

Fetches current Big Ten men's basketball conference standings (rank, team,
conference wins/losses) from ESPN's public API and writes them into a Google
Sheet. Runs daily at 4am (America/New_York) via a scheduled GitHub Actions
workflow, November through March (the season), and stays quiet the rest of
the year — no servers or cluster required.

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

## 6. The workflow is already wired up

`.github/workflows/standings-sync.yml` runs on a cron schedule
(`0 9 * * *` UTC = 4:00 AM America/New_York — basketball season is entirely
within EST, so no DST adjustment needed) and reads the two secrets above.
Nothing more to configure — it activates as soon as the workflow file is on
the repo's default branch.

## 7. Test it on demand

Don't wait for 4am — trigger it manually from the **Actions** tab on
GitHub (select "Sync Big Ten Standings" > **Run workflow**), or:

```bash
gh workflow run standings-sync.yml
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

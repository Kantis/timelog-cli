# timelog-cli

A small CLI for TimeLog (timelog.com) time registrations. It lists the codes you can report on, shows a day, and replaces a whole day from a report file. The time-reporting pipeline uses it as its last step: a skill drafts the report, and this tool posts it.

## Setup

```sh
./build.sh   # builds .build/release/timelog and symlinks ~/.local/bin/timelog
./test.sh    # runs the tests
```

1. Create a personal access token at https://login.timelog.com/personaltoken.
2. Save it in `~/.timelog-pat` and run `chmod 600 ~/.timelog-pat`.

Environment overrides:

- `TIMELOG_PAT_FILE`: path to the token file.
- `TIMELOG_BASE_URL`: the API address. Default: `https://app8.timelog.com/fortnox_new/api/v1`.

## Usage

```sh
timelog whoami                       # check token and API address
timelog codes [--json]               # codes you can report on (* = favourite)
timelog day [2026-11-30] [--json]    # a day's entries and approval status (default: today)
timelog replace report.json --dry-run
timelog replace report.json [--yes]  # asks for confirmation unless --yes is given
```

A report is the complete day. `code` is the task number as `timelog codes` shows it.

```json
{
  "date": "2026-11-30",
  "entries": [
    { "code": "0310", "minutes": 90, "comment": "On-call follow-up" }
  ]
}
```

`replace` works as follows:

- It only changes days whose status is Open.
- It deletes everything already on that day, including entries you added by hand.
- It adds the new entries first. If adding fails, it removes what it just added, so the day ends up as it was.
- If deleting an old entry fails, it lists what's left. Rerunning the same report finishes the job.
- An empty `entries` list clears the day.

It never submits days for approval. You do that in TimeLog.

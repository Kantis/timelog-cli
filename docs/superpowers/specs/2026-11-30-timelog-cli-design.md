# timelog-cli: design

## Why

This tool is one part of an automated time-reporting pipeline. The other parts are the calendar (`cal-events`), shell history, and later Claude hooks; together they produce an activity log. A skill combines that log, the available codes, and a markdown guide to the codes, and drafts a time report for a date. Once Emil accepts the draft, this tool posts it to TimeLog. Emil submits days for approval himself in TimeLog.

The tool does not interpret anything. It never decides which code an activity belongs to. That logic belongs in the skill and the markdown guide, so the pipeline improves without code changes.

## Goals

- Show the codes Emil can report on, as JSON for the skill and as text for people.
- Show what is already registered on a date, including its approval status.
- Replace a date entirely with a report file. The report is the complete day, and anything already on that date, including manual entries, is removed.

## Non-goals

- Submitting or approving timesheets.
- Choosing codes, merging the activity log, or drafting reports.
- Absence, travel time, timers, start and end times, and billable hours.
- Editing or deleting single entries.
- Operations that span several days.

## Anti-goals

These count as failures even if everything else works.

- A day left half-replaced without the tool saying so.
- Changing a day whose approval status is anything other than `Open`.
- Sending the token anywhere except the configured TimeLog API host.

## Approaches considered

- **Swift (chosen).** Same toolchain and pattern as `cal-events`. Produces a single binary with no runtime dependencies. Typed models make it fail loudly if the API shape changes.
- **Python, standard library only.** Fastest to change. Loosely typed JSON, and depends on the system Python.
- **Kotlin/JVM.** Emil's main language. JVM startup is slow for a tool the skill calls often, and the build setup is heavy for something this small.
- **Rejected: shell and curl.** The rollback logic would be fragile.

## Facts from the API spike (2026-11-30)

- Base URL: `https://app8.timelog.com/fortnox_new/api/v1`. Authentication is `Authorization: Bearer <PAT>`, and the token is read from `~/.timelog-pat`.
- `GET user/me` returns `UserID`. Every create request needs this `UserID`.
- `GET time-tracking-item/get-by-date?startDate=D&endDate=D` returns the day's entries in `Entities[].Properties`. Each entry has `TimeRegistrationID` (an int), `TaskID`, `TaskNo`, `TaskName`, `ProjectName`, `Minutes`, and `Comment`. It does not include a GUID.
- `GET time-registration/{TimeRegistrationID}` returns `TimeRegistrationGUID`.
- `DELETE time-registration/{GUID}` returns 200.
- `POST time-registration` needs a client-generated `ID` (GUID). Other fields: `TaskID`, `UserID`, `Date` (`YYYY-MM-DDT00:00:00`), `Hours`, `Minutes`, `Comment`, `AdditionalComment`, `GroupType: 1` (Project), `TimeTrackingFormat: 0`, and `Factor: 100`.
- `GET approval/timesheets/get-status-by-dates?employeeUserId=U&dates=D` returns `ApprovalStatus` as a string. Unsubmitted days report `"Open"`.
- `GET task/search-for-time-tracking?searchText=X` needs a non-empty `searchText`. `searchAll=true` returns 403 for Emil. Each item has `TaskID`, `No`, `Name`, `ParentFullName`, `ProjectID`, `IsFavourite`, and `AdditionalTextIsRequired`. All the codes seen so far require a comment.
- Errors come back as JSON in the shape `{Code, Details[], Message}`.

## Commands

```
timelog whoami                         # user, base URL; sanity check
timelog codes [--json]                 # all reportable codes
timelog day [DATE] [--json]            # entries + approval status (default: today)
timelog replace REPORT.json [--dry-run] [--yes]
```

Report file format. Codes are referenced by their human-readable number (`TaskNo`), which is the number the guide uses.

```json
{
  "date": "2026-11-30",
  "entries": [
    { "code": "0310", "minutes": 90, "comment": "On-call follow-up" }
  ]
}
```

### How `replace` works

1. Validate the report before calling the API for any changes:
   - the date is valid
   - every code resolves to a task
   - minutes are greater than 0

   Comments may be empty (decided 2026-11-30): TimeLog accepts an empty comment even on codes flagged `AdditionalTextIsRequired`, and the UI shows it as no comment.
2. Fetch the day's approval status. If it isn't `Open`, refuse and exit non-zero.
3. Fetch the existing entries and print a plan: the entries that will be removed, the entries that will be added, and the before and after totals.
   - With `--dry-run`, stop here.
   - Without `--yes`, ask for confirmation on the terminal.
4. Create every new entry with a client GUID. If any create fails, delete the entries just created, report the error, and exit non-zero. The day is then unchanged.
5. Delete the old entries: look up each one's GUID with GetByID, then delete it. If a delete fails, report which old entries remain and exit non-zero. Rerunning the same report fixes this, because `replace` is idempotent with respect to the report.
6. Print the resulting day.

## Builder's calls

- **Package layout.** Use a SwiftPM package with a library target that holds the API client, plan, and replace logic, and a thin executable target. Add a `build.sh` that builds a release binary and symlinks it as `~/.local/bin/timelog`, matching `cal-events`.
- **Configuration.** Use the defaults above. Allow overrides through the `TIMELOG_BASE_URL` and `TIMELOG_PAT_FILE` environment variables. Do not use a config file.
- **Code listing.** Search is a substring match and can't be empty. Run one search per digit `0`–`9`, since every task number contains a digit, request a large page size, and de-duplicate by `TaskID`. Verify this against the 38 results that a search for "a" returns. The JSON output lists `taskId`, `code`, `name`, `parent`, `projectId`, `commentRequired`, and `favourite`.
- **Tests.** Unit-test report validation, plan building, and the replace and rollback ordering against a fake API client. Check end to end once against today using a throwaway entry.
- **Repository.** The repo lives at `~/workspace/timelog-cli`. It is a personal repo with remote `git@ghkantis.com:Kantis/timelog-cli.git`.

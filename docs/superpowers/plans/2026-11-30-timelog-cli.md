# timelog-cli Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a Swift CLI, `timelog`. It lists reportable TimeLog codes, shows a day, and replaces a day from a report file, with rollback if creating entries fails.

**Architecture:** A SwiftPM package with three targets: a `TimelogCore` library, a thin `timelog` executable, and `TimelogCoreTests`. All the logic (validation, code merging, plan and replace) is written against a `TimelogAPI` protocol and tested with a fake. The real HTTP client is a separate file with pure request builders and response decoders, which are tested against fixture JSON copied from the API spike.

**Tech Stack:** Swift 6 (Command Line Tools toolchain), SwiftPM, Swift Testing (`import Testing`), Foundation `URLSession`. No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-11-30-timelog-cli-design.md`

## Global Constraints

- Platform: `.macOS(.v14)`. Swift tools version `6.0`.
- Default base URL: `https://app8.timelog.com/fortnox_new/api/v1`. Override: env `TIMELOG_BASE_URL`.
- Token file: `~/.timelog-pat`, trimmed of whitespace. Override: env `TIMELOG_PAT_FILE`. Send it only as `Authorization: Bearer <token>`, and only to the base URL host.
- Dates are `YYYY-MM-DD` strings. Calendar-validate them (reject `2026-02-30`). Send them as `"<date>T00:00:00"` with no timezone conversion.
- Create body fields:
  - `ID`: new lowercase UUID
  - `TaskID`, `UserID`
  - `Date`
  - `Hours`: `Double(minutes)/60`
  - `Minutes`
  - `Comment` and `AdditionalComment`: both set to the report's comment
  - `GroupType: 1`, `TimeTrackingFormat: 0`, `Factor: 100`
- A day may only be changed if its `ApprovalStatus` is `"Open"`.
- Exit codes: `0` ok, `1` runtime or API error or refusal, `2` usage error.
- No dependencies outside Foundation and Swift Testing.

## Review Focus

1. **The base URL returns HTML instead of JSON.** This happens with `app.timelog.com` and with the wrong account. Expect the error to say so and name `TIMELOG_BASE_URL`, not a decoding stack trace. *Task 4.*
2. **The API returns an error body** `{Code, Details[], Message}`. Expect `Message` and every `Details` entry to appear in the error. *Task 4.*
3. **The same code appears twice in a report.** Expect both entries to be created. This is not a validation error. *Task 1.*
4. **The report has several problems** (an unknown code, a missing required comment, `minutes: 0`). Expect all of them reported at once, not just the first. *Task 1.*
5. **The confirmation prompt has no terminal.** If `replace` runs with stdin not a TTY and without `--yes`, expect it to refuse rather than block or assume yes. *Task 5.*

---

## File Structure

```
timelog-cli/
  Package.swift
  build.sh                      # release build + symlink ~/.local/bin/timelog
  README.md
  .gitignore                    # .build/ .DS_Store .swiftpm/
  Sources/TimelogCore/
    Models.swift                # Day, User, Code, Entry, NewRegistration, TimelogError
    Report.swift                # Report decoding + validation → [ResolvedEntry]
    API.swift                   # TimelogAPI protocol
    Codes.swift                 # fetchAllCodes (digit searches, paging, de-dup)
    Replace.swift               # ReplacePlan, makePlan, execute (create → rollback → delete)
    HTTPClient.swift            # Config, request builders, decoders, HTTPTimelogAPI
    Format.swift                # text rendering of codes, day, plan
  Sources/timelog/main.swift    # arg parsing, prompting, exit codes
  Tests/TimelogCoreTests/
    FakeAPI.swift
    ReportTests.swift
    CodesTests.swift
    ReplaceTests.swift
    HTTPClientTests.swift
```

---

### Task 1: Package scaffold, models, report validation

**Files:**
- Create: `Package.swift`, `.gitignore`, `Sources/TimelogCore/Models.swift`, `Sources/TimelogCore/Report.swift`, `Sources/timelog/main.swift` (a stub that prints usage)
- Test: `Tests/TimelogCoreTests/ReportTests.swift`

**Interfaces:**
- Produces:
  - `struct Day: Hashable, Comparable, CustomStringConvertible { init?(_ s: String); let string: String; static func today() -> Day; var apiDateTime: String }`
  - `struct User: Equatable { let userID: Int; let firstName: String }`
  - `struct Code: Equatable, Codable { let taskId: Int; let code: String; let name: String; let parent: String; let projectId: Int; let commentRequired: Bool; let favourite: Bool }`
  - `struct Entry: Equatable { let registrationID: Int; let taskID: Int; let code: String; let taskName: String; let projectName: String; let minutes: Int; let comment: String }`
  - `struct NewRegistration: Equatable { let id: UUID; let taskID: Int; let userID: Int; let day: Day; let minutes: Int; let comment: String }`
  - `struct ResolvedEntry: Equatable { let code: Code; let minutes: Int; let comment: String }`
  - `struct Report: Decodable { let date: String; let entries: [ReportEntry] }`; `struct ReportEntry: Decodable { let code: String; let minutes: Int; let comment: String? }`
  - `func validate(_ report: Report, codes: [Code]) -> Result<(Day, [ResolvedEntry]), ValidationErrors>`, where `struct ValidationErrors: Error { let problems: [String] }`
  - `enum TimelogError: Error, CustomStringConvertible { case config(String), http(status: Int, message: String), notJSON(url: String), refused(String), partial(String) }`

- [ ] **Step 1:** Run `git init`. Create `Package.swift` with targets `TimelogCore`, an executable `timelog` that depends on it, and test target `TimelogCoreTests`. Create `.gitignore`.
- [ ] **Step 2: Write failing tests in `ReportTests.swift`:**
  - `validReportResolves`: report `2026-11-30` with `{code:"0310", minutes:90, comment:"x"}` against codes `[0310 (taskId 309, commentRequired true)]` gives `.success`, day `"2026-11-30"`, and one `ResolvedEntry` with `code.taskId == 309` and `minutes == 90`.
  - `invalidCalendarDateRejected`: `"2026-02-30"` and `"30/11/2026"` both fail, with a problem containing `"date"`.
  - `allProblemsReportedAtOnce`: entries `[{code:"9999",minutes:30,comment:"x"}, {code:"0310",minutes:0,comment:"x"}, {code:"0310",minutes:15,comment:nil}]` give `problems.count == 3`. The problems mention `"9999"`, `"minutes"` and `"comment"`, and each carries its entry index (`"entry 1"`, `"entry 2"`, `"entry 3"`).
  - `codeIsTrimmed`: code `" 0310 "` resolves.
  - `duplicateCodesAllowed`: two `0310` entries resolve to two `ResolvedEntry`s.
  - `emptyEntriesAllowed`: `entries: []` gives `.success` with an empty list. This means "clear the day".
  - `dayApiDateTime`: `Day("2026-11-30")!.apiDateTime == "2026-11-30T00:00:00"`.
- [ ] **Step 3:** Run `swift test`. Expected: compile failure, because the types don't exist yet.
- [ ] **Step 4:** Implement `Models.swift` and `Report.swift`. `Day` validates with a `DateFormatter` that uses POSIX locale and `yyyy-MM-dd`, with `isLenient = false`, and round-trips the string to reject overflow dates. A comment is "missing" when it is nil or whitespace-only.
- [ ] **Step 5:** Run `swift test`. Expected: all `ReportTests` pass.
- [ ] **Step 6:** Commit with message `feat: package scaffold and report validation`. Include the spec and plan files.

### Task 2: API protocol, fake, code listing

**Files:**
- Create: `Sources/TimelogCore/API.swift`, `Sources/TimelogCore/Codes.swift`
- Test: `Tests/TimelogCoreTests/FakeAPI.swift`, `Tests/TimelogCoreTests/CodesTests.swift`

**Interfaces:**
- Consumes: the models from Task 1.
- Produces:
  ```swift
  protocol TimelogAPI: Sendable {
    func currentUser() async throws -> User
    func searchCodes(text: String, page: Int) async throws -> (codes: [Code], totalPages: Int)
    func entries(on day: Day) async throws -> [Entry]
    func approvalStatus(userID: Int, day: Day) async throws -> String
    func registrationGUID(registrationID: Int) async throws -> UUID
    func create(_ r: NewRegistration) async throws
    func delete(guid: UUID) async throws
  }
  func fetchAllCodes(_ api: TimelogAPI) async throws -> [Code]   // sorted by code
  ```
- Also produces `final class FakeAPI: TimelogAPI` (test target, `@unchecked Sendable`, lock-protected). It has the following:
  - In-memory `codesByQuery: [String: [[Code]]]` (pages per query)
  - `entriesByDay: [Day: [Entry]]`
  - `status: [Day: String]` (default `"Open"`)
  - `guids: [Int: UUID]`
  - A `calls: [String]` log, in the form `"create <taskID> <minutes>"`, `"delete <guid>"`, and so on
  - Failure injection: `failCreateAfter: Int?` throws on the (n+1)th create, and `failDeleteOf: Set<UUID>`
  - `create` appends to `entriesByDay`, allocating a registrationID and guid, and `delete` removes the entry, so the fake behaves like a day.

- [ ] **Step 1: Write failing tests in `CodesTests.swift`:**
  - `searchesEachDigitAndDedups`: the fake returns code 0310 for queries `"0"`, `"1"` and `"3"`, and code 1865 for `"1"`, `"5"`, `"6"` and `"8"`. The result is `["0310","1865"]` (sorted), and the fake logged exactly 10 searches, `"0"`…`"9"`, all with page 1.
  - `followsPaging`: query `"1"` has 2 pages. Page 2 is requested and its codes are included.
- [ ] **Step 2:** Run `swift test`. Expected: compile failure.
- [ ] **Step 3:** Implement `fetchAllCodes`. Search the digits sequentially, follow pages while `page < totalPages`, de-duplicate by `taskId`, and sort by `code`.
- [ ] **Step 4:** Run `swift test`. Expected: pass.
- [ ] **Step 5:** Commit with message `feat: api protocol and code listing`.

### Task 3: Replace plan and execution

**Files:**
- Create: `Sources/TimelogCore/Replace.swift`
- Test: `Tests/TimelogCoreTests/ReplaceTests.swift`

**Interfaces:**
- Consumes: `TimelogAPI`, `FakeAPI`, `Day`, `Entry`, `ResolvedEntry`, `NewRegistration`, `TimelogError`.
- Produces:
  ```swift
  struct ReplacePlan: Equatable { let day: Day; let userID: Int; let remove: [Entry]; let add: [NewRegistration]
                                  var minutesBefore: Int; var minutesAfter: Int }
  func makePlan(api: TimelogAPI, day: Day, entries: [ResolvedEntry]) async throws -> ReplacePlan
      // throws TimelogError.refused if approvalStatus != "Open"
  func execute(_ plan: ReplacePlan, api: TimelogAPI) async throws
      // creates all, rolls back on create failure (TimelogError.http rethrown after rollback);
      // then deletes old; any delete failure → TimelogError.partial listing remaining registrationIDs
  ```

- [ ] **Step 1: Write failing tests in `ReplaceTests.swift`.** Use a day with existing entries A (60 min) and B (30 min), and a report with two entries of 45 and 15 min.
  - `planListsRemoveAndAdd`: `remove == [A,B]`, `add.count == 2`, `minutesBefore == 90`, `minutesAfter == 60`, and every add has a distinct UUID and `userID` from `currentUser()`.
  - `refusesWhenNotOpen`: with status `"Submitted"`, `makePlan` throws `.refused`, and the fake logged no create or delete.
  - `createsBeforeDeleting`: after `execute`, the call log shows both creates before any delete, and the day holds exactly the two new entries.
  - `rollsBackOnCreateFailure`: with `failCreateAfter = 1`, `execute` throws. The first created entry was deleted, A and B are still present, and the day equals the original.
  - `deleteFailureReportsRemaining`: with `failDeleteOf = [guid(B)]`, `execute` throws `.partial`, and its description contains B's registrationID. The new entries remain.
  - `emptyReportClearsDay`: the plan with `add == []` executes and leaves the day empty.
- [ ] **Step 2:** Run `swift test`. Expected: compile failure.
- [ ] **Step 3:** Implement `makePlan`: status check, then `currentUser`, then `entries`, then build the adds with `UUID()`. Implement `execute`: sequential creates, a rollback loop on failure (attempt every delete and ignore rollback errors, but include them in the thrown message), then look up `registrationGUID` and delete for each removed entry, collecting failures.
- [ ] **Step 4:** Run `swift test`. Expected: pass.
- [ ] **Step 5:** Commit with message `feat: replace plan with create-then-delete and rollback`.

### Task 4: HTTP client

**Files:**
- Create: `Sources/TimelogCore/HTTPClient.swift`
- Test: `Tests/TimelogCoreTests/HTTPClientTests.swift`, with fixtures inline as string literals (copied from the spike shapes in the spec)

**Interfaces:**
- Consumes: the models and `TimelogAPI` from Tasks 1–2.
- Produces:
  - `struct Config { let baseURL: URL; let token: String; static func load(env: [String:String] = ProcessInfo.processInfo.environment, home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> Config }`. It throws `.config` with the file path if the token file is missing or empty.
  - Request builders, each returning a `URLRequest`. Every builder sets `Authorization` and `Accept: application/json`:
    - `enum Requests { static func me(_ c: Config) -> URLRequest; static func searchCodes(_ c: Config, text: String, page: Int) -> URLRequest; static func entries(_ c: Config, day: Day) -> URLRequest; static func status(_ c: Config, userID: Int, day: Day) -> URLRequest; static func registration(_ c: Config, id: Int) -> URLRequest; static func create(_ c: Config, _ r: NewRegistration) -> URLRequest; static func delete(_ c: Config, guid: UUID) -> URLRequest }`
  - Decoders, each throwing on bad input: `enum Decode { static func user(Data) throws -> User; static func codes(Data) throws -> (codes:[Code], totalPages:Int); static func entries(Data) throws -> [Entry]; static func status(Data, day: Day) throws -> String; static func guid(Data) throws -> UUID }`
  - `func checkResponse(data: Data, response: HTTPURLResponse) throws`
    - If the content type isn't JSON, throw `.notJSON(url:)`. Its description must contain `"TIMELOG_BASE_URL"`.
    - If the status isn't 2xx, throw `.http(status:message:)`, with the message built as `Message` + `"; "`-joined `Details`.
  - `struct HTTPTimelogAPI: TimelogAPI { init(config: Config, session: URLSession = .shared) }`

- [ ] **Step 1: Write failing tests:**
  - `configDefaultsAndOverrides`: a temp token file containing `" tok\n"` gives `token == "tok"` and the default base URL. The env `TIMELOG_BASE_URL` and `TIMELOG_PAT_FILE` override them. A missing file throws, with a message containing the path.
  - `entriesRequestURL`: the URL is `…/time-tracking-item/get-by-date?startDate=2026-11-30&endDate=2026-11-30`, and the header is `Authorization: Bearer tok`.
  - `statusRequestURL`: the URL contains `employeeUserId=1591&dates=2026-11-30`.
  - `searchRequestURL`: it contains `searchText=0`, `$page=2` and `$pagesize=500`.
  - `createBody`: the decoded JSON body has `ID` (lowercase UUID), `TaskID 309`, `UserID 1591`, `Date "2026-11-30T00:00:00"`, `Minutes 90`, `Hours 1.5`, `Comment`/`AdditionalComment "x"`, `GroupType 1`, `TimeTrackingFormat 0` and `Factor 100`. The method is POST and the content type is JSON.
  - `deleteRequest`: method DELETE, path ending `/time-registration/<guid>`.
  - `decodeEntriesFixture`: the spike's get-by-date JSON (one entry: `TimeRegistrationID 675565`, `TaskNo "0310"`, `Minutes 110`) gives one `Entry` with those values.
  - `decodeCodesFixture`: `{"Properties":{"TotalPage":"1",…},"Entities":[{"Properties":{TaskID 1864, No "1865", Name …, ParentFullName "BC27", ProjectID …, IsFavourite false, AdditionalTextIsRequired true}}]}` gives one `Code` with `totalPages == 1`. Note that `TotalPage` is a string.
  - `decodeStatusFixture`: `ApprovalStatus "Open"` for the matching date.
  - `decodeGuidFixture`: `Properties.TimeRegistrationGUID` gives a `UUID`.
  - `htmlResponseIsNotJSON`: content type `text/html` throws `.notJSON`, and the description contains `"TIMELOG_BASE_URL"`.
  - `apiErrorMessageSurfaced`: status 400 with `{"Code":200,"Details":["'ID' must not be empty."],"Message":"Invalid model state error."}` produces a description containing both strings.
- [ ] **Step 2:** Run `swift test`. Expected: compile failure.
- [ ] **Step 3:** Implement. Decode with `JSONSerialization` or `Codable` wrappers (`Entities[].Properties`). `HTTPTimelogAPI` methods run builder → `session.data(for:)` → `checkResponse` → decoder.
- [ ] **Step 4:** Run `swift test`. Expected: pass.
- [ ] **Step 5:** Commit with message `feat: http client for timelog rest api`.

### Task 5: CLI, build, README, end-to-end check, remote

**Files:**
- Create: `Sources/TimelogCore/Format.swift`, `build.sh`, `README.md`
- Modify: `Sources/timelog/main.swift`

**Interfaces:**
- Consumes: everything above.
- Produces: the `timelog` binary.
  - Commands:
    - `whoami`
    - `codes [--json]`
    - `day [DATE] [--json]`
    - `replace REPORT.json [--dry-run] [--yes]`
    - `-h/--help`
  - Text formatting (`Format.swift`):
    - `func render(codes: [Code]) -> String`: one line per code, `code  name  [parent]`, with `*` marking favourites and `(comment required)` where applicable.
    - `func render(day: Day, status: String, entries: [Entry]) -> String`: a header line with the date, the status and the total `h:mm`, then one line per entry, `code  h:mm  taskName — comment`.
    - `func render(plan: ReplacePlan) -> String`: a `Remove:` list, an `Add:` list, and `Total: h:mm → h:mm`.
    - `func hmm(_ minutes: Int) -> String`: `90 → "1:30"`.
  - JSON output:
    - `codes --json`: an array of `Code`, using `Code`'s own keys.
    - `day --json`: `{date, status, entries:[{registrationId, code, taskName, projectName, minutes, comment}]}`.

- [ ] **Step 1:** Add `hmmFormats` to a test file: `hmm(0)=="0:00"`, `hmm(90)=="1:30"`, `hmm(605)=="10:05"`.
- [ ] **Step 2:** Run `swift test`. Expected: fail. Then implement `Format.swift`. Run again. Expected: pass.
- [ ] **Step 3:** Implement `main.swift`.
  - Parse arguments by hand. An unknown flag or a missing argument prints usage and exits 2.
  - `replace` works as follows:
    1. Read and decode the file.
    2. Fetch the codes and validate the report. On failure, print every problem and exit 1.
    3. Build the plan and print it. If `--dry-run`, exit 0.
    4. If not `--yes`: when `isatty(0) == 0`, print `refusing to replace without --yes when stdin is not a terminal` and exit 1. Otherwise prompt `Replace <date>? [y/N] `, and only `y` or `yes` continues.
    5. Run `execute`, then print the resulting day.
  - Errors go to stderr as `error: <description>` and exit 1.
- [ ] **Step 4:** Create `build.sh`, modelled on `~/workspace/cal-events/build.sh`. It runs `swift build -c release`, then `ln -sfn "$PWD/.build/release/timelog" ~/.local/bin/timelog`. Run it. Expected: `timelog --help` prints usage, and `timelog whoami` prints user 1591 and the base URL.
- [ ] **Step 5: Run the read-only checks:**
  - `timelog codes`: expect at least the 38 codes found by searching "a", including `0310 Förvaltning/Maintenance`.
  - `timelog day 2026-11-30`: expect status Open and the existing 110-minute 0310 entry.
- [ ] **Step 6: Run the end-to-end check on a date with no entries.** Do not use 2026-11-30, which has Emil's manual entry.
  1. Run `timelog day 2026-12-01 --json` and confirm `entries == []` with status `Open`. If not, pick the next empty, Open date.
  2. Write `/tmp/tl-e2e.json` with `{"date":"2026-12-01","entries":[{"code":"0310","minutes":15,"comment":"timelog-cli e2e test"}]}`.
  3. Run `--dry-run`, then `--yes`. Expected: the day shows the one entry.
  4. Replace with `{"date":"2026-12-01","entries":[]}` using `--yes`. Expected: the day is empty.
  5. Check that `timelog day 2026-11-30` is unchanged.
- [ ] **Step 7:** Write `README.md` in the same concise style as `cal-events`: what it is, build, token and base URL setup, the four commands with examples, the report format, and the replace semantics in 3 lines.
- [ ] **Step 8:** Commit with message `feat: timelog CLI commands, build script, README`.
- [ ] **Step 9: Set up the remote, following memory `personal-github-repos`:**
  1. Run `gh auth switch -u Kantis`, then `gh repo create Kantis/timelog-cli --private --description "CLI for TimeLog time registrations"`, then `gh auth switch -u Kantis-Fortnox`.
  2. Run `git remote add origin git@ghkantis.com:Kantis/timelog-cli.git`, then `git push -u origin main`.
  3. Expected: `git ls-remote origin` shows `main`.

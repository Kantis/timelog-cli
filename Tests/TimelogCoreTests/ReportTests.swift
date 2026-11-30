import Foundation
import Testing
@testable import TimelogCore

let maintenance = Code(taskId: 309, code: "0310", name: "Förvaltning/Maintenance", parent: "",
                       projectId: 48, commentRequired: true, favourite: true)

func report(_ date: String, _ entries: [ReportEntry]) -> Report {
    Report(date: date, entries: entries)
}

@Test func validReportResolves() throws {
    let result = validate(report("2026-11-30", [ReportEntry(code: "0310", minutes: 90, comment: "x")]),
                          codes: [maintenance])
    let (day, entries) = try result.get()
    #expect(day.string == "2026-11-30")
    #expect(entries.count == 1)
    #expect(entries[0].code.taskId == 309)
    #expect(entries[0].minutes == 90)
}

@Test(arguments: ["2026-02-30", "30/11/2026"])
func invalidCalendarDateRejected(date: String) {
    let result = validate(report(date, []), codes: [maintenance])
    guard case .failure(let errors) = result else {
        Issue.record("expected failure for \(date)"); return
    }
    #expect(errors.problems.contains { $0.contains("date") })
}

@Test func allProblemsReportedAtOnce() {
    let result = validate(report("2026-11-30", [
        ReportEntry(code: "9999", minutes: 30, comment: "x"),
        ReportEntry(code: "0310", minutes: 0, comment: "x"),
        ReportEntry(code: "0310", minutes: 15, comment: nil),
    ]), codes: [maintenance])
    guard case .failure(let errors) = result else {
        Issue.record("expected failure"); return
    }
    #expect(errors.problems.count == 3)
    #expect(errors.problems[0].contains("entry 1") && errors.problems[0].contains("9999"))
    #expect(errors.problems[1].contains("entry 2") && errors.problems[1].contains("minutes"))
    #expect(errors.problems[2].contains("entry 3") && errors.problems[2].contains("comment"))
}

@Test func whitespaceCommentCountsAsMissing() {
    let result = validate(report("2026-11-30", [ReportEntry(code: "0310", minutes: 15, comment: "  ")]),
                          codes: [maintenance])
    guard case .failure(let errors) = result else {
        Issue.record("expected failure"); return
    }
    #expect(errors.problems.count == 1)
}

@Test func codeIsTrimmed() throws {
    let result = validate(report("2026-11-30", [ReportEntry(code: " 0310 ", minutes: 15, comment: "x")]),
                          codes: [maintenance])
    #expect(try result.get().1.first?.code.taskId == 309)
}

@Test func duplicateCodesAllowed() throws {
    let result = validate(report("2026-11-30", [
        ReportEntry(code: "0310", minutes: 15, comment: "a"),
        ReportEntry(code: "0310", minutes: 30, comment: "b"),
    ]), codes: [maintenance])
    #expect(try result.get().1.count == 2)
}

@Test func emptyEntriesAllowed() throws {
    let result = validate(report("2026-11-30", []), codes: [maintenance])
    #expect(try result.get().1.isEmpty)
}

@Test func dayApiDateTime() {
    #expect(Day("2026-11-30")!.apiDateTime == "2026-11-30T00:00:00")
}

@Test func reportDecodesFromJSON() throws {
    let json = #"{"date":"2026-11-30","entries":[{"code":"0310","minutes":90,"comment":"x"},{"code":"0310","minutes":5}]}"#
    let r = try JSONDecoder().decode(Report.self, from: Data(json.utf8))
    #expect(r.entries.count == 2)
    #expect(r.entries[1].comment == nil)
}

import Foundation
import Testing
@testable import TimelogCore

@Test func hmmFormats() {
    #expect(hmm(0) == "0:00")
    #expect(hmm(90) == "1:30")
    #expect(hmm(605) == "10:05")
}

@Test func dayRenderingShowsStatusTotalAndEntries() {
    let out = render(day: Day("2026-11-30")!, status: "Open", entries: [
        Entry(registrationID: 1, taskID: 309, code: "0310", taskName: "Maintenance", projectName: "P",
              minutes: 110, comment: "on-call"),
    ])
    #expect(out.contains("2026-11-30"))
    #expect(out.contains("Open"))
    #expect(out.contains("1:50"))
    #expect(out.contains("0310") && out.contains("Maintenance") && out.contains("on-call"))
}

@Test func planRenderingShowsRemoveAddAndTotals() {
    let day = Day("2026-12-01")!
    let plan = ReplacePlan(
        day: day, userID: 1,
        remove: [Entry(registrationID: 1, taskID: 309, code: "0310", taskName: "Maintenance", projectName: "",
                       minutes: 60, comment: "old")],
        add: [NewRegistration(id: UUID(), taskID: 309, userID: 1, day: day, minutes: 15, comment: "new")])
    let out = render(plan: plan, codes: [code(309, "0310")])
    #expect(out.contains("Remove:"))
    #expect(out.contains("Add:"))
    #expect(out.contains("old") && out.contains("new"))
    #expect(out.contains("1:00 → 0:15"))
}

@Test func codesRenderingMarksFavouritesAndRequiredComments() {
    let fav = Code(taskId: 1, code: "0310", name: "Maintenance", parent: "BC27", projectId: 1,
                   commentRequired: true, favourite: true)
    let out = render(codes: [fav])
    #expect(out.contains("*"))
    #expect(out.contains("0310") && out.contains("Maintenance") && out.contains("[BC27]"))
    #expect(out.contains("(comment required)"))
}

@Test func codesRenderingShowsProject() {
    let c = Code(taskId: 309, code: "0310", name: "Förvaltning/Maintenance", parent: "", projectId: 48,
                 commentRequired: true, favourite: false, project: "Betala Senare")
    #expect(render(codes: [c]).contains("Betala Senare"))
}

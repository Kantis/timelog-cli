import Foundation
import Testing
@testable import TimelogCore

private let base = "https://app8.timelog.com/fortnox_new/api/v1"
private let config = Config(baseURL: URL(string: base)!, token: "tok")
private let day = Day("2026-11-30")!

private func tempTokenFile(_ contents: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("pat-\(UUID())")
    try contents.write(to: url, atomically: true, encoding: .utf8)
    return url
}

// MARK: Config

@Test func configDefaultsAndOverrides() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID())")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    try " tok\n".write(to: home.appendingPathComponent(".timelog-pat"), atomically: true, encoding: .utf8)

    let c = try Config.load(env: [:], home: home)
    #expect(c.token == "tok")
    #expect(c.baseURL.absoluteString == base)

    let other = try tempTokenFile("other")
    let o = try Config.load(env: ["TIMELOG_BASE_URL": "https://example.test/x/api/v1",
                                  "TIMELOG_PAT_FILE": other.path], home: home)
    #expect(o.token == "other")
    #expect(o.baseURL.absoluteString == "https://example.test/x/api/v1")
}

@Test func missingTokenFileNamesPath() {
    let home = URL(fileURLWithPath: "/nonexistent-\(UUID())")
    do {
        _ = try Config.load(env: [:], home: home)
        Issue.record("expected failure")
    } catch {
        #expect("\(error)".contains(home.appendingPathComponent(".timelog-pat").path))
    }
}

@Test func emptyTokenFileRejected() throws {
    let f = try tempTokenFile("  \n")
    #expect(throws: TimelogError.self) { try Config.load(env: ["TIMELOG_PAT_FILE": f.path]) }
}

// MARK: Requests

@Test func entriesRequestURL() {
    let r = Requests.entries(config, day: day)
    #expect(r.url!.absoluteString == "\(base)/time-tracking-item/get-by-date?startDate=2026-11-30&endDate=2026-11-30&$page=1&$pagesize=500")
    #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
    #expect(r.value(forHTTPHeaderField: "Accept") == "application/json")
}

@Test func statusRequestURL() {
    let r = Requests.status(config, userID: 1591, day: day)
    #expect(r.url!.absoluteString.contains("/approval/timesheets/get-status-by-dates?"))
    #expect(r.url!.absoluteString.contains("employeeUserId=1591&dates=2026-11-30"))
}

@Test func searchRequestURL() {
    let s = Requests.searchCodes(config, text: "0", page: 2).url!.absoluteString
    #expect(s.contains("/task/search-for-time-tracking?"))
    #expect(s.contains("searchText=0"))
    #expect(s.contains("$page=2"))
    #expect(s.contains("$pagesize=500"))
}

@Test func meAndRegistrationRequestURLs() {
    #expect(Requests.me(config).url!.absoluteString == "\(base)/user/me")
    #expect(Requests.registration(config, id: 675565).url!.absoluteString == "\(base)/time-registration/675565")
}

@Test func createBody() throws {
    let id = UUID(uuidString: "C1CFFD83-1696-40D1-9F1E-7AC7330DB3C1")!
    let r = Requests.create(config, NewRegistration(id: id, taskID: 309, userID: 1591, day: day, minutes: 90, comment: "x"))
    #expect(r.httpMethod == "POST")
    #expect(r.url!.absoluteString == "\(base)/time-registration")
    #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/json")
    let body = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]
    #expect(body["ID"] as? String == "c1cffd83-1696-40d1-9f1e-7ac7330db3c1")
    #expect(body["TaskID"] as? Int == 309)
    #expect(body["UserID"] as? Int == 1591)
    #expect(body["Date"] as? String == "2026-11-30T00:00:00")
    #expect(body["Minutes"] as? Int == 90)
    #expect(body["Hours"] as? Double == 1.5)
    #expect(body["Comment"] as? String == "x")
    #expect(body["AdditionalComment"] as? String == "x")
    #expect(body["GroupType"] as? Int == 1)
    #expect(body["TimeTrackingFormat"] as? Int == 0)
    #expect(body["Factor"] as? Int == 100)
}

@Test func deleteRequest() {
    let g = UUID()
    let r = Requests.delete(config, guid: g)
    #expect(r.httpMethod == "DELETE")
    #expect(r.url!.absoluteString == "\(base)/time-registration/\(g.uuidString.lowercased())")
    #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
}

// MARK: Decoders (fixtures copied from the API spike)

@Test func decodeUserFixture() throws {
    let json = #"{"Properties":{"UserID":1591,"ID":"cbbb8ac3-3397-4073-9ec6-946453dae42c","FirstName":"Emil ","Initials":"EK"},"Links":[]}"#
    #expect(try Decode.user(Data(json.utf8)) == User(userID: 1591, firstName: "Emil"))
}

@Test func decodeEntriesFixture() throws {
    let json = #"""
    {"Properties":{"TotalRecord":"1"},"Entities":[{"Properties":{"CustomerID":667,"ProjectID":48,
     "ProjectName":"Betala Senare","ProjectNo":"P25.0009","TaskID":309,"TaskName":"Förvaltning/Maintenance",
     "TaskNo":"0310","TimeRegistrationID":675565,"UserID":1591,"Date":"2026-11-30T00:00:00","Comment":"",
     "Hours":1.83,"Minutes":110,"AdditionalTextField":"","TimeRegistrationApprovalStatus":0,
     "StartTime":null,"EndTime":null}}],"Links":[]}
    """#
    let entries = try Decode.entries(Data(json.utf8))
    #expect(entries == [Entry(registrationID: 675565, taskID: 309, code: "0310", taskName: "Förvaltning/Maintenance",
                              projectName: "Betala Senare", minutes: 110, comment: "")])
}

@Test func decodeCodesFixture() throws {
    let json = #"""
    {"Properties":{"TotalRecord":"38","TotalPage":"1","PageNumber":"1"},"Entities":[{"Properties":{
     "ID":"0f4c1c6e-0000-0000-0000-000000000000","TaskID":1864,"Name":"Migrate from creditsafe-warehouse",
     "No":"1865","ProjectID":77,"ParentTaskID":0,"ParentFullName":"BC27","IsFavourite":false,
     "IsDefaultBillable":false,"AdditionalTextIsRequired":true}}],"Links":[]}
    """#
    let (codes, pages) = try Decode.codes(Data(json.utf8))
    #expect(pages == 1)
    #expect(codes == [Code(taskId: 1864, code: "1865", name: "Migrate from creditsafe-warehouse", parent: "BC27",
                           projectId: 77, commentRequired: true, favourite: false)])
}

@Test func decodeStatusFixture() throws {
    let json = #"""
    {"Entities":[{"Properties":{"ApprovalStatus":"Open","Hours":1.83,"Date":"2026-11-30T00:00:00",
     "RejectedRegistrations":[]}}],"Links":[]}
    """#
    #expect(try Decode.status(Data(json.utf8), day: day) == "Open")
}

@Test func decodeGuidFixture() throws {
    let json = #"{"Properties":{"TimeRegistrationGUID":"ac4f58b5-b3e9-4333-8744-32b092dd7670","TimeRegistrationID":675565}}"#
    #expect(try Decode.guid(Data(json.utf8)) == UUID(uuidString: "ac4f58b5-b3e9-4333-8744-32b092dd7670"))
}

// MARK: Responses

private func response(_ status: Int, _ contentType: String) -> HTTPURLResponse {
    HTTPURLResponse(url: URL(string: "\(base)/user/me")!, statusCode: status, httpVersion: nil,
                    headerFields: ["Content-Type": contentType])!
}

@Test func htmlResponseIsNotJSON() {
    do {
        try checkResponse(data: Data("<!doctype html>".utf8), response: response(200, "text/html; charset=UTF-8"))
        Issue.record("expected failure")
    } catch {
        #expect(error as? TimelogError == .notJSON(url: "\(base)/user/me"))
        #expect("\(error)".contains("TIMELOG_BASE_URL"))
    }
}

@Test func apiErrorMessageSurfaced() {
    let body = #"{"Code":200,"Details":["'ID' must not be empty."],"Message":"Invalid model state error."}"#
    do {
        try checkResponse(data: Data(body.utf8), response: response(400, "application/json; charset=utf-8"))
        Issue.record("expected failure")
    } catch {
        #expect("\(error)".contains("Invalid model state error."))
        #expect("\(error)".contains("'ID' must not be empty."))
        #expect("\(error)".contains("400"))
    }
}

@Test func okJSONResponsePasses() throws {
    try checkResponse(data: Data("{}".utf8), response: response(200, "application/json; charset=utf-8"))
}

@Test func deleteWithEmptyBodyPasses() throws {
    try checkResponse(data: Data("null".utf8), response: response(200, "application/json; charset=utf-8"))
    try checkResponse(data: Data(), response: response(200, ""))
}

// MARK: Found during the end-to-end check

@Test func decodeEmptyDayHasNoEntities() throws {
    let json = #"{"Properties":{"TotalRecord":"0","TotalPage":"0","PageNumber":"1"},"Links":[]}"#
    #expect(try Decode.entries(Data(json.utf8)) == [])
    #expect(try Decode.codes(Data(json.utf8)).codes == [])
}

@Test func searchRequestExpandsProject() {
    #expect(Requests.searchCodes(config, text: "0", page: 1).url!.absoluteString.contains("$expand=project"))
}

@Test func decodeCodesIncludesProjectName() throws {
    let json = #"""
    {"Properties":{"TotalPage":"1"},"Entities":[{"Properties":{"TaskID":309,"Name":"Förvaltning/Maintenance",
     "No":"0310","ProjectID":48,"ParentFullName":"","IsFavourite":true,"AdditionalTextIsRequired":true,
     "Project":{"ProjectID":48,"Name":"Betala Senare","No":"P25.0009"}}}]}
    """#
    #expect(try Decode.codes(Data(json.utf8)).codes.first?.project == "Betala Senare")
}

// MARK: Final review fixes

final class StubProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) -> String)?
    nonisolated(unsafe) static var requested: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requested.append(request.url!.absoluteString)
        let body = Self.handler!(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json; charset=utf-8"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func entryJSON(_ id: Int) -> String {
    #"{"Properties":{"TimeRegistrationID":\#(id),"TaskID":309,"TaskNo":"0310","TaskName":"M","ProjectName":"P","Minutes":15,"Comment":""}}"#
}

@Test func entriesFollowsPages() async throws {
    StubProtocol.requested = []
    StubProtocol.handler = { r in
        let page = r.url!.absoluteString.contains("$page=2") ? 2 : 1
        return #"{"Properties":{"TotalRecord":"2","TotalPage":"2","PageNumber":"\#(page)"},"Entities":[\#(entryJSON(page))]}"#
    }
    let cfg = URLSessionConfiguration.ephemeral
    cfg.protocolClasses = [StubProtocol.self]
    let api = HTTPTimelogAPI(config: config, session: URLSession(configuration: cfg))

    let entries = try await api.entries(on: day)

    #expect(entries.map(\.registrationID) == [1, 2])
    #expect(StubProtocol.requested.allSatisfy { $0.contains("$pagesize=500") })
}

@Test func defaultSessionDoesNotCacheResponses() {
    let session = HTTPTimelogAPI.makeSession()
    #expect(session.configuration.urlCache == nil)
    #expect(session.configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
}

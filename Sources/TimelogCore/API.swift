import Foundation

/// The TimeLog operations the CLI needs. `HTTPTimelogAPI` talks to the real API; tests use a fake.
public protocol TimelogAPI: Sendable {
    func currentUser() async throws -> User
    func searchCodes(text: String, page: Int) async throws -> (codes: [Code], totalPages: Int)
    func entries(on day: Day) async throws -> [Entry]
    func approvalStatus(userID: Int, day: Day) async throws -> String
    func registrationGUID(registrationID: Int) async throws -> UUID
    func create(_ r: NewRegistration) async throws
    func delete(guid: UUID) async throws
}

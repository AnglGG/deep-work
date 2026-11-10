import Foundation
@testable import DesktopComposition
import NativeApp

@MainActor func test_shouldRejectUnknownOperation_whenMailboxRequestIsAuthenticated(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let runtime = try NativeRuntime(directory: root, clock: Clock(), service: CalendarServiceFake())
    let mailbox = LocalHistoryMailbox(directory: root.appendingPathComponent("control"), runtime: runtime)
    let request = LocalHistoryMailbox.Request(token: mailbox.token, operation: "unsupported", id: "record",
        version: nil, objective: nil, kind: nil, note: nil, start: nil, end: nil)
    let response = mailbox.handleHistoryRequest(request)
    try check("Unknown operation never dispatches a history mutation", !response.ok && response.error == "unknown_operation" && runtime.sessions.records().isEmpty)
}

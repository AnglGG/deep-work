import Foundation
@testable import DesktopComposition
import NativeApp

@MainActor func test_shouldDiagnoseReadFailure_whenMailboxDirectoryIsMissing(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let runtime = try NativeRuntime(directory: root.appendingPathComponent("state"), clock: Clock(), service: CalendarServiceFake())
    let mailbox = LocalHistoryMailbox(directory: root.appendingPathComponent("missing"), runtime: runtime)
    var operations: [String] = []
    mailbox.onDiagnostic = { operation, _ in operations.append(operation) }
    mailbox.process()
    try check("Mailbox listing failures carry safe operation context", operations == ["list_requests"])
}

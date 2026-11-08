import Foundation

/// Organizer integration checks (fakes only: Todoist, Google, Claude, MCP client).
@MainActor func organizerChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try organizerWindowChecks(root.appendingPathComponent("window"), check)
}

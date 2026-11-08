import Foundation

/// Organizer integration checks (fakes only: Todoist, Google, Claude, MCP client).
@MainActor func organizerChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try organizerWindowChecks(root.appendingPathComponent("window"), check)
    try organizerActionChecks(root.appendingPathComponent("actions"), check)
    try organizerAIChecks(root.appendingPathComponent("ai"), check)
    try organizerDayChecks(root.appendingPathComponent("day"), check)
}

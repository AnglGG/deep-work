import Foundation

/// Organizer integration checks (fakes only: Todoist, Google, Claude, MCP client).
@MainActor func organizerChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try organizerWindowChecks(root.appendingPathComponent("window"), check)
    try organizerActionChecks(root.appendingPathComponent("actions"), check)
    try organizerBlockChecks(root.appendingPathComponent("blocks"), check)
    try organizerDragChecks(root.appendingPathComponent("drag"), check)
    try organizerMidnightChecks(root.appendingPathComponent("midnight"), check)
    try organizerReconnectChecks(root.appendingPathComponent("reconnect"), check)
    try organizerDriftChecks(root.appendingPathComponent("drift"), check)
    try organizerAIChecks(root.appendingPathComponent("ai"), check)
    try organizerDayChecks(root.appendingPathComponent("day"), check)
    try organizerGestorPlanChecks(root.appendingPathComponent("gestor-plan"), check)
    try organizerDistractionChecks(root.appendingPathComponent("distraction"), check)
    try organizerStartupChecks(root.appendingPathComponent("startup"), check)
    try organizerWorkedChecks(root.appendingPathComponent("worked"), check)
    try organizerLogChecks(root.appendingPathComponent("log"), check)
    try organizerDoneTaskChecks(root.appendingPathComponent("done-tasks"), check)
    try organizerTaskEditorChecks(root.appendingPathComponent("task-editor"), check)
    try organizerDeadlineFlagChecks(root.appendingPathComponent("deadline-flags"), check)
    try organizerProjectChecks(root.appendingPathComponent("projects"), check)
    try organizerDayPlanChecks(root.appendingPathComponent("day-plan"), check)
    try organizerAgentChecks(root.appendingPathComponent("agents"), check)
    try organizerLookChecks(root.appendingPathComponent("look"), check)
    // The hidden fixture windows still hold layout and display work; let it run now so the groups after this one
    // (the mailbox idle count, latencies) do not measure it.
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
}

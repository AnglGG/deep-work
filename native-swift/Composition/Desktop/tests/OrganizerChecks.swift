import Foundation

/// Organizer integration checks (fakes only: Todoist, Google).
@MainActor func organizerChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try organizerWindowChecks(root.appendingPathComponent("window"), check)
    try organizerTitleBarChecks(root.appendingPathComponent("title-bar"), check)
    try organizerFirstFocusChecks(root.appendingPathComponent("first-focus"), check)
    try organizerDiscardChecks(root.appendingPathComponent("discard"), check)
    try organizerRowStartChecks(root.appendingPathComponent("row-start"), check)
    try organizerMenuKeyChecks(root.appendingPathComponent("menu-keys"), check)
    try organizerActionChecks(root.appendingPathComponent("actions"), check)
    try organizerBlockChecks(root.appendingPathComponent("blocks"), check)
    try organizerDragChecks(root.appendingPathComponent("drag"), check)
    try organizerCieloChecks(root.appendingPathComponent("cielo"), check)
    try organizerMidnightChecks(root.appendingPathComponent("midnight"), check)
    try organizerReconnectChecks(root.appendingPathComponent("reconnect"), check)
    try organizerDayChecks(root.appendingPathComponent("day"), check)
    try organizerNotionSetupChecks(root.appendingPathComponent("notion-setup"), check)
    try organizerStartupChecks(root.appendingPathComponent("startup"), check)
    try organizerWorkedChecks(root.appendingPathComponent("worked"), check)
    try organizerLogChecks(root.appendingPathComponent("log"), check)
    try organizerDoneTaskChecks(root.appendingPathComponent("done-tasks"), check)
    try organizerDeliveryChecks(root.appendingPathComponent("deliveries"), check)
    try organizerTaskEditorChecks(root.appendingPathComponent("task-editor"), check)
    try organizerDeadlineFlagChecks(root.appendingPathComponent("deadline-flags"), check)
    try organizerProjectChecks(root.appendingPathComponent("projects"), check)
    try organizerDayPlanChecks(root.appendingPathComponent("day-plan"), check)
    try organizerTodayChecks(root.appendingPathComponent("today"), check)
    try organizerFocusChecks(root.appendingPathComponent("focus"), check)
    try organizerRecordingChecks(root.appendingPathComponent("recording"), check)
    try organizerBlockBandChecks(root.appendingPathComponent("block-bands"), check)
    try organizerDesignBChecks(root.appendingPathComponent("design-b"), check)
    try organizerSimpleChecks(root.appendingPathComponent("simple"), check)
    try organizerKeepAwakeChecks(root.appendingPathComponent("keep-awake"), check)
    try organizerLookChecks(root.appendingPathComponent("look"), check)
    // The hidden fixture windows still hold layout and display work; let it run now so the groups after this one
    // (the mailbox idle count, latencies) do not measure it.
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
}

import Foundation

/// Organizer integration checks (fakes only: Todoist, Google), each on its own.
@MainActor func organizerSections(_ root: URL, _ check: @escaping (String, Bool) throws -> Void) -> [Part] {
    let sections: [(String, @MainActor (URL, (String, Bool) throws -> Void) throws -> Void)] = [
        ("window", organizerWindowChecks),
        ("title-bar", organizerTitleBarChecks),
        ("first-focus", organizerFirstFocusChecks),
        ("discard", organizerDiscardChecks),
        ("row-start", organizerRowStartChecks),
        ("menu-keys", organizerMenuKeyChecks),
        ("actions", organizerActionChecks),
        ("room", organizerRoomChecks),
        ("undo", organizerUndoChecks),
        ("blocks", organizerBlockChecks),
        ("drag", organizerDragChecks),
        ("cielo", organizerCieloChecks),
        ("midnight", organizerMidnightChecks),
        ("reconnect", organizerReconnectChecks),
        ("search", organizerSearchChecks),
        ("day", organizerDayChecks),
        ("notion-setup", organizerNotionSetupChecks),
        ("startup", organizerStartupChecks),
        ("worked", organizerWorkedChecks),
        ("log", organizerLogChecks),
        ("done-tasks", organizerDoneTaskChecks),
        ("deliveries", organizerDeliveryChecks),
        ("task-editor", organizerTaskEditorChecks),
        ("task-project", organizerTaskProjectChecks),
        ("deadline-flags", organizerDeadlineFlagChecks),
        ("projects", organizerProjectChecks),
        ("free", organizerFreeChecks),
        ("board", organizerBoardChecks),
        ("plans", organizerPlanChecks),
        ("day-plan", organizerDayPlanChecks),
        ("today", organizerTodayChecks),
        ("focus", organizerFocusChecks),
        ("recording", organizerRecordingChecks),
        ("block-bands", organizerBlockBandChecks),
        ("design-b", organizerDesignBChecks),
        ("simple", organizerSimpleChecks),
        ("keep-awake", organizerKeepAwakeChecks),
        ("look", organizerLookChecks),
    ]
    return sections.map { name, section in ("organizer/" + name, { try MainActor.assumeIsolated {
        try section(root.appendingPathComponent(name), check)
        // The hidden fixture windows still hold layout and display work; let it run now so what comes after
        // (the mailbox idle count, latencies) does not measure it.
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    } }) }
}

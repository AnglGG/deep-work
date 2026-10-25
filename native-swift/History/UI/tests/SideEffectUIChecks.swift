import AppKit
import Sessions
import Progress
import HistoryUI

func sideEffectUIChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("host-callbacks")
    let store = try FixtureStore(directory), clock = Clock(), settings = Settings(directory)
    let sessions = try makeSessions(storage: store, clock: clock)
    try seed(sessions, clock: clock, count: 1)
    let commands = try makeSessionHistory(reading: sessions)
    let progress = ProgressController(reading: sessions, storage: settings, exporter: store)
    let blocked = directory.appendingPathComponent("blocked-export")
    try Data("fixture".utf8).write(to: blocked)
    var notice = "", hostUndo: (() -> Void)?, changes = 0
    let screen = HistoryScreen(reading: sessions, commands: commands, progress: progress,
        exportDestination: DirectoryProgressExport(directory: blocked),
        notice: { text, undo, _ in notice = text; hostUndo = undo }, changed: { changes += 1 })
    let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = screen; screen.layoutSubtreeIfNeeded()
    try click(screen, "history-options")
    settings.fails = true
    try click(screen, "goal-up")
    try checks.expect("Failed goal action keeps confirmed settings and notifies host", try progress.snapshot().goalMinutes == 180 && !notice.isEmpty)
    do { try progress.changePeriod("today"); throw NSError(domain:"failed period accepted",code:1) } catch {}
    try checks.expect("Failed period API keeps confirmed selection", try progress.snapshot().period == "week")
    settings.fails = false
    try click(screen, "goal-up"); try progress.changePeriod("today")
    try checks.expect("Settings action retries commit through storage", try progress.snapshot().goalMinutes == 210 && progress.snapshot().period == "today")
    notice = ""
    try click(screen, "history-export")
    try checks.expect("Real isolated export write failure reaches UI notice", !notice.isEmpty && !FileManager.default.fileExists(atPath: blocked.appendingPathComponent("deep-work.json").path))
    let id = sessions.records()[0].id
    try click(screen, "delete-" + id)
    try checks.expect("Host receives semantic undo after confirmed delete", sessions.records().isEmpty && hostUndo != nil)
    hostUndo?()
    try checks.expect("Host callback restores through owner and refreshes consumers", sessions.records().first?.id == id && changes == 3)
    let longNote = Array(repeating: "Una nota extensa conserva todos sus párrafos al expandirse.", count: 12).joined(separator: "\n")
    _ = try commands.edit(id: id, patch: HistoryPatch(note: longNote)); screen.refresh()
    if !hasText(screen, longNote) { try click(screen, "details-" + id) }
    let row = find(screen, "delete-" + id)!.superview!
    let note = row.subviews.first { $0.identifier?.rawValue == "note" } as! NSTextField
    try checks.expect("Expanded long notes allocate full wrapping height", note.stringValue == longNote && note.maximumNumberOfLines == 0 && note.frame.height > 48)
    notice = ""
    let missingPort = HistoryScreen(reading: sessions, commands: commands,
        progress: ProgressController(reading: sessions, storage: settings),
        exportDestination: DirectoryProgressExport(directory: directory), notice: { text, _, _ in notice = text })
    window.contentView = missingPort; missingPort.layoutSubtreeIfNeeded()
    try click(missingPort, "history-options"); try click(missingPort, "history-export")
    try checks.expect("Missing export port reports failure without partial success", !notice.isEmpty && !FileManager.default.fileExists(atPath: directory.appendingPathComponent("deep-work.json").path))
    try checks.expect("Host callback fixture remains hidden and inactive", !window.isVisible && !NSApp.isActive)
}

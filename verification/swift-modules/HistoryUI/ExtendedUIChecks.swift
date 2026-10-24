import AppKit
import Sessions
import Progress
import HistoryUI

func extendedUIChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("pagination")
    let store = try FixtureStore(directory), clock = Clock(), settings = Settings(directory)
    let sessions = try makeSessions(storage: store, clock: clock)
    try seed(sessions, clock: clock, count: 25)
    let commands = try makeSessionHistory(reading: sessions)
    for (index, record) in sessions.records().enumerated() {
        _ = try commands.edit(id: record.id, patch: HistoryPatch(objective: "Objetivo \(index)"))
    }
    let progress = ProgressController(reading: sessions, storage: settings, now: { Date(timeIntervalSince1970: clock.now / 1000) })
    let screen = HistoryScreen(reading: sessions, commands: commands, progress: progress)
    let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = screen; screen.layoutSubtreeIfNeeded()
    let lastID = sessions.records()[24].id
    try checks.expect("Initial page keeps older records available", find(screen, "delete-" + lastID) == nil && find(screen, "history-more") != nil)
    try click(screen, "history-more")
    try checks.expect("More action focuses first newly revealed delete control", window.firstResponder === find(screen, "delete-" + sessions.records()[20].id))
    try checks.expect("Real More control reveals remaining history", find(screen, "delete-" + lastID) != nil && find(screen, "history-more") == nil)
    try checks.expect("Other objective disclosure starts collapsed", find(screen, "objective-others") != nil)
    try click(screen, "objective-others")
    try checks.expect("Objective disclosure expands remaining groups", (find(screen, "objective-others") as! NSButton).accessibilityValue() as? String == "Expandido")
    let day = find(screen, "chart-day-6")!
    window.makeFirstResponder(day)
    screen.refresh()
    try checks.expect("Refresh retains actual focused chart control", window.firstResponder === day && find(screen, "chart-day-6") === day)
    let left = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 123)!
    day.keyDown(with: left)
    try checks.expect("Local arrow event moves chart focus", window.firstResponder === find(screen, "chart-day-5"))
    window.makeFirstResponder(nil)
    let hover = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 1, trackingNumber: 0, userData: nil)!
    day.mouseEntered(with: hover)
    try checks.expect("Local pointer entry selects chart readout", !hasText(screen, "Últimos 7 días"))
    day.mouseExited(with: hover)
    try checks.expect("Local pointer exit restores seven-day readout", hasText(screen, "Últimos 7 días"))
    let popup = find(screen, "kind-" + lastID) as! NSPopUpButton
    window.makeFirstResponder(popup)
    popup.selectItem(at: 1); popup.sendAction(popup.action, to: popup.target)
    try checks.expect("Popup action changes saved type", sessions.records()[24].kind == "shallow")
    try checks.expect("Kind action restores keyboard focus to refreshed control", window.firstResponder === find(screen, "kind-" + lastID))
    store.fails = true
    try click(screen, "delete-" + lastID)
    try checks.expect("Failed delete control preserves all rows", sessions.records().count == 25)
    store.fails = false
    try checks.expect("Extended UI remains hidden and inactive", !window.isVisible && !NSApp.isActive)
}

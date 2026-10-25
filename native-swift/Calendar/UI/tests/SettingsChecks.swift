import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

func settingsChecks(_ root: URL, _ checks: Checks) throws {
    let storage = MemorySettings(), service = Service(), clock = Clock()
    storage.values = ["calendarEnabled": .bool(false), "calendarVisibleIDs": .array([])]
    let sessions = try makeSessions(storage: MemorySessions(), clock: clock)
    let calendar = try controller(storage, service, sessions, clock)
    let screen = CalendarScreen(controller: calendar)
    service.permission = .unknown
    var dismissed = false
    let chooser = CalendarChooser(screen: screen, onDismiss: { dismissed = true })
    chooser.frame = NSRect(x: 0, y: 0, width: 320, height: 380)
    let window = NSWindow(contentRect: chooser.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = chooser
    try checks.check("Opening settings never requests permission or enables sync", service.requests == 0 && !calendar.settings.enabled && chooser.options.isEmpty)
    chooser.buttons[1].performClick(nil)
    try checks.check("Explicit access refreshes writable and readonly choices without enabling", service.requests == 1 && chooser.visible.count == 2 && chooser.destination.numberOfItems == 1 && !calendar.settings.enabled)
    chooser.enabled.state = .on; chooser.destination.selectItem(at: 0)
    chooser.visible[1].state = .on
    storage.fail = true; chooser.buttons[0].performClick(nil)
    try checks.check("Failed save retains draft, panel and prior committed state", !dismissed && !chooser.message.isEmpty && !calendar.settings.enabled && chooser.visible[1].state == .on)
    storage.fail = false; chooser.buttons[0].performClick(nil)
    try checks.check("Settings save separates destination from readonly visibility", dismissed && calendar.settings.destination == "work" && calendar.settings.visibleIDs == ["shared"] && calendar.settings.enabled)
    let reopened = CalendarChooser(screen: screen)
    reopened.visible.forEach { $0.state = .off }; reopened.save()
    let restored = try controller(storage, service, sessions, clock)
    try checks.check("Intentional empty survives reopening and controller restart", restored.settings.visibleIDs.isEmpty && restored.settings.destination == "work")
    for permission in [CalendarPermission.denied, .restricted, .writeOnly] {
        service.permission = permission; dismissed = false
        let denied = CalendarChooser(screen: screen, onDismiss: { dismissed = true })
        denied.buttons[1].performClick(nil); denied.save()
        try checks.check("Limited permission never claims connected or repeats prompt \(permission)", service.requests == 1 && !dismissed && !denied.message.isEmpty && denied.options.isEmpty)
        denied.enabled.state = .off; denied.save()
        try checks.check("Limited permission permits disabling without losing selection \(permission)", dismissed && !calendar.settings.enabled && calendar.settings.destination == "work")
        try calendar.configure(enabled: true)
    }
    service.permission = .fullAccess
    let changed = CalendarChooser(screen: screen)
    changed.visible[1].state = .on; changed.captureDraft()
    service.options.removeFirst(); changed.reloadOptions(); changed.enabled.state = .on; changed.save()
    try checks.check("External readonly option never becomes destination and draft survives", !changed.message.isEmpty && changed.draftIDs.contains("shared") && calendar.settings.destination == "work")
    service.calendarFails = true; changed.reloadOptions()
    try checks.check("Calendar discovery error is retryable without losing draft", !changed.message.isEmpty && changed.draftIDs.contains("shared"))
    service.calendarFails = false; service.options = []
    let empty = CalendarChooser(screen: screen); empty.save()
    try checks.check("Missing calendars gives actionable retry without invalid save", empty.status.stringValue.contains("editable") && calendar.settings.destination == "work")
    service.options = [CalendarOption(id: "work", title: String(repeating: "Calendario largo ", count: 9))]
    for dark in [false, true] {
        screen.setDark(dark)
        let panel = CalendarChooser(screen: screen); panel.frame = chooser.frame; window.contentView = panel
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.makeFirstResponder(panel.buttons[0]); panel.layoutSubtreeIfNeeded()
        try snapshot(panel, root.appendingPathComponent("settings-\(dark ? "dark" : "light").png"))
        try checks.check("Settings actions fit and keyboard focus is local", panel.buttons.allSatisfy { panel.bounds.contains($0.frame) } && window.firstResponder === panel.buttons[0])
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 53)!
        panel.keyDown(with: escape)
    }
    try checks.check("Settings tests never show a window or activate", !window.isVisible && !NSApp.isActive)
}

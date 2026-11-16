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
    // Ajustes › Calendarios: two columns, calendars grouped by account, a checkbox each.
    let account = "Google · ana@example.com"
    service.options = [CalendarOption(id: "primary", title: "ana@example.com", source: account, isDefault: true),
                       CalendarOption(id: "birthdays", title: "Cumpleaños", source: "iCloud", writable: false),
                       CalendarOption(id: "uni", title: "Universidad", source: account),
                       CalendarOption(id: "holidays", title: "Festivos en España", source: "iCloud", writable: false)]
    try calendar.saveSettings(enabled: true, destination: "primary", visibleIDs: ["primary"])
    for dark in [false, true] {
        screen.setDark(dark)
        // As in the organizer's Ajustes popover: the window's background under the tab.
        let wide = CalendarChooser(screen: screen), appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        let backdrop = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600)); backdrop.wantsLayer = true
        appearance.performAsCurrentDrawingAppearance { backdrop.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
        window.setContentSize(backdrop.frame.size); window.contentView = backdrop; window.appearance = appearance
        wide.frame = backdrop.bounds; backdrop.addSubview(wide); backdrop.layoutSubtreeIfNeeded()
        try snapshot(backdrop, root.appendingPathComponent("settings-wide-\(dark ? "dark" : "light").png"))
        try checks.check("Wide chooser groups calendars by account \(dark)", wide.wide && wide.options.map(\.id) == ["primary", "uni", "birthdays", "holidays"]
            && wide.groups.map(\.label.stringValue) == ["ANA@EXAMPLE.COM", "ICLOUD"] && wide.visible.count == 4
            && wide.visible.allSatisfy { wide.bounds.contains(wide.convert($0.frame, from: wide.list)) }
            && wide.destination.itemTitles == ["ana@example.com", "Universidad — ana@example.com"])
    }
    let wide = CalendarChooser(screen: screen); wide.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
    wide.visible[1].performClick(nil); wide.save()
    try checks.check("Ticking «Universidad» shows it after «Guardar»", Set(calendar.settings.visibleIDs) == ["primary", "uni"] && calendar.settings.destination == "primary")
    service.options.append(CalendarOption(id: "new", title: "Nuevo", source: account))
    let open = CalendarChooser(screen: screen); open.visible[0].state = .off; open.reloadIfChanged()
    try checks.check("A calendar that arrives while Ajustes is open joins the list and keeps the draft", open.options.contains { $0.id == "new" }
        && open.visible[0].state == .off && open.groups.count == 2)
    service.calendarFails = true
    let loading = CalendarChooser(screen: screen)
    service.calendarFails = false; loading.reloadIfChanged()
    try checks.check("Calendars that arrive after a failed read clear its message", !loading.options.isEmpty && loading.message.isEmpty)
    service.calendarFails = true
    let failing = CalendarChooser(screen: screen)
    service.calendarFails = false; storage.fail = true; failing.save(); storage.fail = false
    let saveError = failing.message; failing.reloadIfChanged()
    try checks.check("A failed save keeps its message when calendars arrive", !saveError.isEmpty && failing.message == saveError && !failing.options.isEmpty)
    try checks.check("Settings tests never show a window or activate", !window.isVisible && !NSApp.isActive)
}

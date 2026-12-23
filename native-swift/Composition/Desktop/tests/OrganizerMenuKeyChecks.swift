import AppKit
@testable import DesktopComposition
import CalendarDomain
@testable import CalendarUI
@testable import CaptureUI
import NativeApp
@testable import PlannerUI
@testable import TasksUI
@testable import AppShell

/// ⌘↵, ⌘P and ⌘. are the menu's only where the menu can use them: in the capture, in Ajustes and in the block's editor they
/// reach whoever has the keyboard. Each key goes as AppKit takes it: the window in front, then the menu, then who has the focus.
@MainActor func organizerMenuKeyChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try eachMenuItsKeysChecks(root.appendingPathComponent("menus"), check)
    let fixture = try OrganizerFixture(root); _ = try fixture.start()
    let organizer = fixture.organizer, shell = fixture.app.shell!, menu = shell.makeMenu(), main = fixture.window.window
    enum Taken: String { case window, menu, focus }
    @discardableResult func press(_ characters: String, _ code: UInt16, in window: NSWindow) -> Taken {
        shell.keyWindow = { window }
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                     characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        if window.performKeyEquivalent(with: event) { return .window }
        if menu.performKeyEquivalent(with: event) { return .menu }
        window.firstResponder?.keyDown(with: event); return .focus
    }
    func running() -> Bool { fixture.runtime.sessions.snapshot().active?.phase == "running" }
    func idle() -> Bool { fixture.runtime.sessions.snapshot().active == nil }

    // Ajustes › Calendarios: ⌘↵ saves, and no block starts behind it.
    var saved = false
    let chooser = CalendarChooser(controller: fixture.runtime.calendar) { saved = true }
    let settings = NSWindow(contentRect: chooser.frame, styleMask: [.borderless], backing: .buffered, defer: true)
    settings.contentView = chooser; settings.makeFirstResponder(chooser)
    let enter = press("\r", 36, in: settings)
    try check("Ajustes › Calendarios: ⌘↵ saves (\(enter.rawValue))", saved && idle())
    let stop = [press("p", 35, in: settings), press(".", 47, in: settings)]
    try check("…and ⌘P and ⌘. are not kept by lines that cannot be used (\(stop.map(\.rawValue)))", !stop.contains(.menu) && idle())

    // The block's editor, in a window of its own as its sheet.
    let block = fixture.event("Informe", fixture.at(16), fixture.at(17)); fixture.service.events.append(block)
    fixture.runtime.calendar.refresh(); organizer.render(); organizer.editBlock(block.eventID)
    let editor = organizer.screen.blockEditor!
    editor.removeFromSuperview()
    let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 700), styleMask: [.borderless], backing: .buffered, defer: true)
    sheet.contentView!.addSubview(editor); editor.title.stringValue = "Informe final"; sheet.makeFirstResponder(editor.title)
    let kept = press("\r", 36, in: sheet)
    try check("The block's editor: ⌘↵ saves (\(kept.rawValue))", organizer.screen.blockEditor == nil && fixture.service.events.contains { $0.title == "Informe final" } && idle())

    // The capture, with a block under way: ⌘. closes it and the block goes on.
    organizer.startBlock(block.eventID)
    var closed = 0
    let panel = CapturePanel(content: organizer.capture); organizer.capture.onDismiss = { closed += 1 }
    organizer.capture.focusField()
    let dot = press(".", 47, in: panel)
    try check("The capture: ⌘. closes it and the block goes on (\(dot.rawValue), closed \(closed))", dot != .menu && closed == 1 && running())
    let created = fixture.service.events.count, line = press("\r", 36, in: panel)
    try check("…nor ⌘↵ (\(line.rawValue))", line != .menu && running() && fixture.service.events.count == created)
    try check("⌘P pauses from the capture too: nobody else uses it", press("p", 35, in: panel) == .menu && !running() && !idle())

    // In the window all three do their work.
    main.makeFirstResponder(nil)
    press("p", 35, in: main)
    try check("In the window ⌘P goes on", running())
    press(".", 47, in: main)
    try check("…and ⌘. ends the block", idle())
}

/// «Tarea» and «Bloque» each show all their keys, whatever was open before. AppKit shows a key in one menu only, so none of theirs may be in another.
@MainActor private func eachMenuItsKeysChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let fixture = try OrganizerFixture(root); _ = try fixture.start()
    let organizer = fixture.organizer, column = organizer.screen.column, planner = organizer.screen.planner
    let block = fixture.event("Informe", fixture.at(16), fixture.at(17)); fixture.service.events.append(block)
    fixture.runtime.calendar.refresh(); organizer.render()
    let bar = fixture.app.shell!.makeMenu()
    func menu(_ title: String) -> NSMenu { bar.items.compactMap(\.submenu).first { $0.title == title }! }
    // As a finger goes along the bar: the next one is made before the last has closed.
    for (turn, title) in ["Tarea", "Bloque", "Tarea", "Bloque"].enumerated() {
        if title == "Tarea" { fixture.window.window.makeFirstResponder(column.orderedRows[0]) } else { planner.select(block.eventID) }
        let own = menu(title); own.delegate?.menuNeedsUpdate?(own)
        let others = bar.items.compactMap(\.submenu).filter { $0 !== own }.flatMap(\.items)
        let hidden = own.items.filter { line in !line.keyEquivalent.isEmpty && others.contains { $0.keyEquivalent == line.keyEquivalent && $0.keyEquivalentModifierMask == line.keyEquivalentModifierMask } }
        // «Copiar» and «Pegar» are said in «Edición», which is always there.
        try check("«\(title)» shows all its keys, opened after the other (\(turn + 1), hidden: \(hidden.map(\.title)))",
            own.items.contains { $0.title.hasPrefix("Eliminar") && $0.keyEquivalent == "\u{8}" } && Set(hidden.map(\.title)).isSubset(of: ["Copiar", "Pegar"]))
    }
}

import AppKit
import Sessions
import Infrastructure
@testable import AppShell

func menuLifecycleChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("menu-lifecycle"); try seed(directory)
    let clock = Clock(), owner = try makeSessions(storage: CompatibleSessionStore(directory: directory), clock: clock)
    let content = NSView()
    var actions: [ShellAction] = [], foreground = 0, shows = 0, toggles = 0
    let host = try ShellHost(commands: owner, reading: owner, clock: clock,
        content: ShellContent(view: content),
        factories: ShellAdapterFactories(pulse: { Pulse() }), action: { actions.append($0) })
    let controller = ShellWindowController(host: host)
    var notchEnabled = true
    host.notchEnabled = { notchEnabled }
    host.onShow = { shows += 1 }; host.onForeground = { foreground += 1 }; host.toggleNotch = { toggles += 1; notchEnabled.toggle() }
    let menuBefore = NSApp.mainMenu
    let menu = host.makeMenu()
    try checks.expect("Building menu never installs it into application", NSApp.mainMenu === menuBefore)
    func click(_ item: NSMenuItem) { item.target?.perform(item.action, with: item) }
    click(menu.items[0].submenu!.items.first { $0.title == "Abrir carpeta de datos" }!)
    click(menu.items[0].submenu!.items.first { $0.title == "Contador en el notch" }!)
    try checks.expect("Application menu forwards its actions and notch preference controls", actions == [.revealData] && toggles == 1 && menu.items[0].submenu!.items.first { $0.title == "Contador en el notch" }?.state == .off)
    // «Controles del bloque» (⌘⇧B): the keyboard's way into the notch, enabled only while a session is open.
    let controls = menu.items[0].submenu!.items.first { $0.title == "Controles del bloque" } as? ShellMenuItem
    let shortcuts = menu.items.compactMap(\.submenu).flatMap(\.items).filter { !$0.keyEquivalent.isEmpty }
        .map { $0.keyEquivalent.lowercased() + "\($0.keyEquivalentModifierMask.rawValue)" }
    try checks.expect("The app menu offers «Controles del bloque» ⌘⇧B, a shortcut no other item uses, disabled with no session",
        controls?.keyEquivalent == "b" && controls?.keyEquivalentModifierMask == [.command, .shift] && Set(shortcuts).count == shortcuts.count
            && controls?.validateMenuItem(controls!) == false && !host.focusNotch())
    let nativeReturn = key("\r", window: controller.window)
    let repeated = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
        windowNumber: controller.window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: true, keyCode: 0)!
    try checks.expect("Held shortcut cannot repeatedly toggle session", !host.handleKey(repeated) && owner.snapshot().active == nil)
    let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 24))
    content.addSubview(editor); controller.window.makeFirstResponder(editor)
    _ = host.view.performKeyEquivalent(with: key("z", window: controller.window))
    try checks.expect("Host leaves text undo with the local editor instead of Calendar", !actions.contains(.undo))
    // «Edición > Deshacer» while writing in the capture, a window of its own over this one.
    let over = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: [.borderless], backing: .buffered, defer: true)
    let writing = NSTextView(frame: NSRect(x: 0, y: 0, width: 180, height: 24)); writing.allowsUndo = true
    over.contentView!.addSubview(writing); over.makeFirstResponder(writing)
    controller.window.makeFirstResponder(nil); host.keyWindow = { over }
    var takenBack = 0; host.offerUndo("Bloque eliminado") { takenBack += 1 }
    writing.insertText("comprar pan", replacementRange: NSRange(location: 0, length: 0))
    let undoItem = menu.items.compactMap(\.submenu).flatMap(\.items).first { $0.title == "Deshacer" }!
    click(undoItem)
    try checks.expect("Undo while writing in the capture takes back the text, never the block behind", takenBack == 0 && writing.string.isEmpty)
    over.makeFirstResponder(nil); click(undoItem)
    try checks.expect("…nor with the capture open and nothing written", takenBack == 0)
    host.keyWindow = { nil }; click(undoItem)
    try checks.expect("…and back in the window it undoes the block", takenBack == 1)
    controller.window.makeFirstResponder(editor)
    host.shortcutsProtected = { true }
    _ = host.view.performKeyEquivalent(with: nativeReturn)
    try checks.expect("A protected editor keeps the session shortcuts", owner.snapshot().active == nil)
    host.shortcutsProtected = { false }
    controller.window.makeFirstResponder(nil)
    controller.observeLifecycle()
    try owner.start(objective: "Suspensión")
    let notchOff = controls?.validateMenuItem(controls!) == false
    notchEnabled = true
    try checks.expect("…enabled once a session is open and the notch is on; without a notch surface it focuses nothing",
        notchOff && controls?.validateMenuItem(controls!) == true && !host.focusNotch())
    var suspensions = 0
    host.lifecycleSuspension = {
        suspensions += 1
        if owner.snapshot().active?.phase == "running" { try owner.pause() }
        try owner.checkpoint()
    }
    clock.now += 2000
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
    try checks.expect("Registered sleep adapter routes pause and confirmed checkpoint", owner.snapshot().active?.phase == "paused" && owner.snapshot().elapsedMs == 2000 && suspensions == 1)
    let elapsed = owner.snapshot().elapsedMs
    clock.now += 60000
    controller.reopen()
    host.foreground()
    try checks.expect("Reopen and foreground callbacks preserve paused session", shows == 1 && foreground == 1 && owner.snapshot().elapsedMs == elapsed)
    host.handleKey(key(".", window: controller.window))
    try checks.expect("Command period finishes through real owner", owner.records().count == 1 && owner.snapshot().active == nil)
    // The work's own lines: only when they can be done, and never while the capture or Ajustes have the keyboard.
    var started = 0; host.onStartNext = { started += 1 }
    func line(_ titles: String...) -> ShellMenuItem { menu.items[0].submenu!.items.first { titles.contains($0.title) } as! ShellMenuItem }
    func enabled(_ item: ShellMenuItem) -> Bool { item.validateMenuItem(item) }
    let next = line("Empezar el bloque siguiente"), pause = line("Pausar", "Reanudar"), finish = line("Terminar")
    host.keyWindow = { controller.window }
    let idle = [next, pause, finish].map(enabled), capture = NSPanel(); host.keyWindow = { capture }
    let elsewhere = enabled(next); host.keyWindow = { controller.window }
    click(next); try owner.start(objective: "Menú")
    let working = [next, pause, finish].map(enabled); click(pause); let resumes = enabled(pause) && pause.title == "Reanudar" && owner.snapshot().active?.phase == "paused"
    host.keyWindow = { capture }
    let apart = [next, pause, finish].map(enabled)
    // The capture over another app, with no key window known.
    host.keyWindow = { nil }; host.active = { false }
    let behind = [next, pause, finish].map(enabled); host.active = { true }
    let front = [next, pause, finish].map(enabled); host.keyWindow = { controller.window }
    try checks.expect("The menu starts, pauses and finishes only what it can, and from the main window (\(idle) \(working) \(apart))", idle == [true, false, false] && !elsewhere && started == 1
        && working == [false, true, true] && resumes && apart == [false, true, false]
        && behind == [false, true, false] && front == [false, true, true])
    // With the capture in front ⌘. is the capture's: the menu leaves it alone. Back in the window it ends the block.
    host.keyWindow = { capture }
    let kept = menu.performKeyEquivalent(with: key(".", window: controller.window)), going = owner.snapshot().active != nil
    host.keyWindow = { controller.window }
    try checks.expect("A line of the menu that cannot be used leaves its key to who has the keyboard", !kept && going)
    try checks.expect("…and takes it when it can", menu.performKeyEquivalent(with: key(".", window: controller.window)) && owner.snapshot().active == nil)
    host.onStartNext = nil
    try checks.expect("Window delegate closes by hiding after persistence", !controller.windowShouldClose(controller.window) && !controller.window.isVisible)
    try checks.expect("Menu and lifecycle fixtures stay inactive with no visible windows", !NSApp.isActive && NSApp.windows.allSatisfy { !$0.isVisible })
}

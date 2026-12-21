import AppKit
import Sessions
import Infrastructure
@testable import AppShell

func menuLifecycleChecks(_ root: URL, _ checks: Checks) throws {
    let directory = root.appendingPathComponent("menu-lifecycle"); try seed(directory)
    let clock = Clock(), owner = try makeSessions(storage: CompatibleSessionStore(directory: directory), clock: clock)
    var intercepted: [ShellAction] = [], actions: [ShellAction] = [], foreground = 0, shows = 0, toggles = 0
    let host = try ShellHost(commands: owner, reading: owner, clock: clock,
        appearance: makeShellAppearanceStorage(directory: directory),
        slots: ShellSlots(session: ShellContent(view: NSView(), command: { intent in
            if intent == .toggle { intercepted.append(intent); return true }; return false
        }), history: ShellContent(view: NSView()), calendar: ShellContent(view: NSView()), sound: ShellContent(view: NSView())),
        factories: ShellAdapterFactories(pulse: { Pulse() }), action: { actions.append($0) })
    let controller = ShellWindowController(host: host)
    var notchEnabled = true
    host.notchEnabled = { notchEnabled }
    host.onShow = { shows += 1 }; host.onForeground = { foreground += 1 }; host.toggleNotch = { toggles += 1; notchEnabled.toggle() }
    let menuBefore = NSApp.mainMenu
    let menu = host.makeMenu()
    try checks.expect("Building menu never installs it into application", NSApp.mainMenu === menuBefore)
    func click(_ item: NSMenuItem) { item.target?.perform(item.action, with: item) }
    click(menu.items[2].submenu!.items[1])
    try checks.expect("Native menu navigation invokes host action", host.destination == .history)
    click(menu.items[0].submenu!.items.first { $0.title == "Exportar historial…" }!)
    click(menu.items[0].submenu!.items.first { $0.title == "Contador en el notch" }!)
    try checks.expect("Application menu forwards export and notch preference controls", actions.contains(.exportHistory) && toggles == 1 && menu.items[0].submenu!.items.first { $0.title == "Contador en el notch" }?.state == .off)
    // «Controles del bloque» (⌘⇧B): the keyboard's way into the notch, enabled only while a session is open.
    let controls = menu.items[0].submenu!.items.first { $0.title == "Controles del bloque" } as? ShellMenuItem
    let shortcuts = menu.items.compactMap(\.submenu).flatMap(\.items).filter { !$0.keyEquivalent.isEmpty }
        .map { $0.keyEquivalent.lowercased() + "\($0.keyEquivalentModifierMask.rawValue)" }
    try checks.expect("The app menu offers «Controles del bloque» ⌘⇧B, a shortcut no other item uses, disabled with no session",
        controls?.keyEquivalent == "b" && controls?.keyEquivalentModifierMask == [.command, .shift] && Set(shortcuts).count == shortcuts.count
            && controls?.validateMenuItem(controls!) == false && !host.focusNotch())
    let nativeReturn = key("\r", window: controller.window)
    host.handleKey(nativeReturn)
    try checks.expect("Session incoming handler retains authority over UI-specific start/editor behavior", intercepted == [.toggle] && owner.snapshot().active == nil && host.destination == .session)
    let repeated = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
        windowNumber: controller.window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: true, keyCode: 0)!
    try checks.expect("Held shortcut cannot repeatedly toggle session", !host.handleKey(repeated) && intercepted.count == 1)
    let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 24))
    host.slots.session.view.addSubview(editor); controller.window.makeFirstResponder(editor)
    host.shortcutsProtected = { false }
    _ = host.view.performKeyEquivalent(with: key("z", window: controller.window))
    try checks.expect("Host leaves text undo with the local editor instead of Calendar", !actions.contains(.undo))
    _ = host.view.performKeyEquivalent(with: nativeReturn)
    try checks.expect("Objective editing still permits Command Return", intercepted.count == 2)
    host.shortcutsProtected = { true }
    _ = host.view.performKeyEquivalent(with: nativeReturn)
    try checks.expect("Review editor protects session shortcuts", intercepted.count == 2)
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
    try checks.expect("Command period finishes through real owner and selects Session", owner.records().count == 1 && owner.snapshot().active == nil && host.destination == .session)
    host.chooseAppearance(.dark); host.chooseAppearance(.system); host.systemDark = true
    try checks.expect("System appearance follows host environment without changing records", host.view.dark && host.appearance == .system && owner.records().count == 1)
    host.systemDark = false
    try checks.expect("System appearance follows back to light", !host.view.dark)
    try checks.expect("Window delegate closes by hiding after persistence", !controller.windowShouldClose(controller.window) && !controller.window.isVisible)
    try checks.expect("Menu and lifecycle fixtures stay inactive with no visible windows", !NSApp.isActive && NSApp.windows.allSatisfy { !$0.isVisible })
}

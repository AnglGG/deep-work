import AppKit

extension ShellHost {
    @discardableResult public func handleKey(_ event: NSEvent, editingText: Bool = false, protectsSession: Bool = true) -> Bool {
        guard event.type == .keyDown, !event.isARepeat, event.modifierFlags.contains(.command),
              !event.modifierFlags.contains(.option) else { return false }
        guard view.modalContent() == nil else { return false }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        // ⇧⌘Z is the text's «Rehacer»: never another undo.
        if key == "z", editingText || event.modifierFlags.contains(.shift) { return false }
        if editingText && protectsSession && [".", "\r"].contains(key) { return false }
        switch key {
        // Writing, ⌘↵ belongs to the text: it starts nothing.
        case "\r": if reading.snapshot().active == nil, let onStartNext { guard !editingText else { return false }; onStartNext() } else { perform(.toggle) }
        case "p": pauseOrResume()
        case ".": guard reading.snapshot().active != nil else { return false }; perform(.finish)
        case "z": undoLast()
        case "0": reopen()
        case "k": guard let onCommandK else { return false }; onCommandK()
        default: return false
        }
        return true
    }
    /// ⌘P: the same key both ways, never a new session.
    func pauseOrResume() {
        // Held down, the menu gets the repetitions the window refuses.
        guard NSApp.currentEvent.map({ $0.type == .keyDown && $0.isARepeat }) != true else { return }
        if ["running", "paused"].contains(reading.snapshot().active?.phase) { perform(.toggle) }
    }
    public func makeMenu() -> NSMenu {
        let bar = ShellMenuBar()
        let appItem = NSMenuItem(); bar.addItem(appItem)
        let appMenu = NSMenu(title: "Deep Work"); appItem.submenu = appMenu
        for (title, key, intent) in [("Acerca de Deep Work", "", ShellAction.about),
            ("Mostrar Deep Work", "0", .show),
            ("Abrir carpeta de datos", "", .revealData), ("Salir de Deep Work", "q", .quit)] {
            appMenu.addItem(ShellMenuItem(title, key: key) { [weak self] in self?.perform(intent) })
        }
        appMenu.insertItem(ShellMenuItem("Ajustes…", key: ",") { [weak self] in self?.showCalendarSettings() }, at: 1)
        // What the keyboard does with the work under way; each line only when it can be done.
        let active = { [weak self] in self?.reading.snapshot().active }
        let next = ShellMenuItem("Empezar el bloque siguiente", key: "\r") { [weak self] in self?.onStartNext?() }
        next.enabledWhen = { [weak self] in
            guard let self, ownsKeyboard, !(view.window?.firstResponder is NSTextView) else { return false }
            return active() == nil && onStartNext != nil
        }
        let pause = ShellMenuItem("Pausar", key: "p") { [weak self] in self?.pauseOrResume() }
        pause.enabledWhen = { [weak pause] in
            pause?.title = active()?.phase == "paused" ? "Reanudar" : "Pausar"
            // Nobody else uses ⌘P: it works from a block's card and the notch too.
            return ["running", "paused"].contains(active()?.phase)
        }
        let finish = ShellMenuItem("Terminar", key: ".") { [weak self] in self?.perform(.finish) }
        finish.enabledWhen = { [weak self] in self?.ownsKeyboard == true && active() != nil }
        // Keyboard entry into the notch, right under them; only while a session is open and the notch shows.
        let controls = ShellMenuItem("Controles del bloque", key: "b") { [weak self] in self?.focusNotch() }
        controls.keyEquivalentModifierMask = [.command, .shift]
        controls.enabledWhen = { [weak self] in self.map { $0.reading.snapshot().active != nil && $0.notchEnabled() } ?? false }
        if let show = appMenu.items.firstIndex(where: { $0.title == "Mostrar Deep Work" }) {
            for item in [controls, finish, pause, next] { appMenu.insertItem(item, at: show + 1) }
        }
        let notch = ShellMenuItem("Contador en el notch") {}
        notch.invoke = { [weak self, weak notch] in
            self?.toggleNotch(); notch?.state = self?.notchEnabled() == true ? .on : .off
        }
        notch.state = notchEnabled() ? .on : .off; appMenu.insertItem(notch, at: 3)
        appMenu.insertItem(withTitle: "Ocultar Deep Work", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h", at: appMenu.items.count - 1)
        let editItem = NSMenuItem(); bar.addItem(editItem)
        let edit = NSMenu(title: "Edición"); editItem.submenu = edit
        edit.addItem(ShellMenuItem("Deshacer", key: "z") { [weak self] in
            guard let self else { return }
            // Where one is writing, in the window or in the capture over it, the text's own: nothing of the day changes behind.
            let window = keyWindow() ?? view.window
            if let text = window?.firstResponder as? NSTextView { text.undoManager?.undo() } else if window === view.window || window is NotchPanel { undoLast() }
        })
        for (title, selector, key) in [("Cortar", "cut:", "x"), ("Copiar", "copy:", "c"),
            ("Pegar", "paste:", "v"), ("Seleccionar todo", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        edit.addItem(.separator())
        edit.addItem(ShellMenuItem("Buscar…", key: "f") { [weak self] in self?.onSearch() })
        liveMenus = choiceMenus.map { ShellLiveMenu(items: $0.items) }
        for (choice, live) in zip(choiceMenus, liveMenus) {
            let item = NSMenuItem(); bar.addItem(item)
            let menu = NSMenu(title: choice.title); menu.autoenablesItems = false; menu.delegate = live; item.submenu = menu
        }
        if let items = viewMenuItems?(), !items.isEmpty {
            let viewItem = NSMenuItem(); bar.addItem(viewItem)
            let menu = NSMenu(title: "Visualización"); viewItem.submenu = menu
            items.forEach(menu.addItem)
        }
        return bar
    }
}
/// A menu made again each time it opens. It shows its keys and takes none: whoever has the focus does, so a letter is only
/// a letter while one writes.
final class ShellLiveMenu: NSObject, NSMenuDelegate {
    private let items: () -> NSMenu
    init(items: @escaping () -> NSMenu) { self.items = items }
    func menuNeedsUpdate(_ menu: NSMenu) {
        // AppKit shows a key in one menu only: «Eliminar ⌫» of a task, left in the other, would hide the block's.
        for other in menu.supermenu?.items.compactMap(\.submenu) ?? [] where other.delegate is ShellLiveMenu { other.removeAllItems() }
        menu.removeAllItems()
        let now = items()
        for item in now.items { now.removeItem(item); menu.addItem(item) }
    }
    func menuHasKeyEquivalent(_ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
                              action: UnsafeMutablePointer<Selector?>) -> Bool { false }
}
/// AppKit gives a line's key to that line even when it cannot be used, and nobody else hears it: with the capture in front,
/// «Terminar» would keep the ⌘. that closes it. Here an unusable line leaves its key to the window.
final class ShellMenuBar: NSMenu {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let held = event.modifierFlags.intersection([.command, .option, .control, .shift]), key = event.charactersIgnoringModifiers?.lowercased()
        let line = items.compactMap(\.submenu).flatMap(\.items).compactMap { $0 as? ShellMenuItem }.first { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == held }
        if let line, line.enabledWhen?() == false { return false }
        // «Tarea» and «Bloque» keep nothing between one opening and the next: what is left in them would take its key.
        for item in items where item.submenu?.delegate is ShellLiveMenu { item.submenu?.removeAllItems() }
        return super.performKeyEquivalent(with: event)
    }
}
final class ShellMenuItem: NSMenuItem, NSMenuItemValidation {
    var invoke: () -> Void
    /// Nil: always enabled.
    var enabledWhen: (() -> Bool)?
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool { enabledWhen?() ?? true }
    init(_ title: String, key: String = "", invoke: @escaping () -> Void) {
        self.invoke = invoke
        super.init(title: title, action: #selector(clicked), keyEquivalent: key); target = self
    }
    required init(coder: NSCoder) { fatalError("Unavailable") }
    @objc func clicked() { invoke() }
}

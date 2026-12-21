import AppKit

extension ShellHost {
    @discardableResult public func handleKey(_ event: NSEvent, editingText: Bool = false, protectsSession: Bool = true) -> Bool {
        guard event.type == .keyDown, !event.isARepeat, event.modifierFlags.contains(.command),
              !event.modifierFlags.contains(.option) else { return false }
        guard view.modalContent() == nil else { return false }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if let number = Int(key), (1...3).contains(number) { guard !view.singleScreen else { return false }; navigate(ShellDestination(rawValue: number - 1)!); return true }
        if editingText && key == "z" { return false }
        if editingText && protectsSession && ["d", ".", "\r"].contains(key) { return false }
        switch key {
        case "\r": if !view.singleScreen { navigate(.session) }; perform(.toggle)
        case "p": perform(.pause)
        case "d": perform(.distraction)
        case ".": guard reading.snapshot().active != nil else { return false }
            if !view.singleScreen { navigate(.session) }; perform(.finish)
        case "j": perform(.agenda)
        case "z": if undoAction != nil && noticeUndoes { undoNotice() } else { perform(.undo) }
        case "0": reopen()
        case "k": guard let onCommandK else { return false }; onCommandK()
        default: return false
        }
        return true
    }
    public func makeOptionsMenu() -> NSMenu {
        let menu = NSMenu()
        let appearanceMenu = NSMenu(title: "Apariencia")
        for (title, value) in [("Sistema", ShellAppearance.system), ("Claro", .light), ("Oscuro", .dark)] {
            let item = ShellMenuItem(title) { [weak self] in self?.chooseAppearance(value) }
            item.state = appearance == value ? .on : .off; appearanceMenu.addItem(item)
        }
        let appearanceItem = NSMenuItem(title: "Apariencia", action: nil, keyEquivalent: "")
        appearanceItem.submenu = appearanceMenu; menu.addItem(appearanceItem)
        menu.addItem(ShellMenuItem(settingsTitle) { [weak self] in self?.showCalendarSettings() })
        guard !view.singleScreen else { return menu }
        menu.addItem(ShellMenuItem("Exportar historial…") { [weak self] in self?.perform(.exportHistory) })
        menu.addItem(ShellMenuItem("Créditos de la música…") { [weak self] in self?.perform(.credits) })
        return menu
    }
    func showOptions() {
        guard view.presentationsAllowed else { return }
        makeOptionsMenu().popUp(positioning: nil, at: NSPoint(x: view.more.frame.minX, y: view.more.frame.maxY), in: view)
    }
    public func makeMenu() -> NSMenu {
        let bar = NSMenu()
        let appItem = NSMenuItem(); bar.addItem(appItem)
        let appMenu = NSMenu(title: "Deep Work"); appItem.submenu = appMenu
        // The single screen drops the history export and the music credits with Historial and Música.
        let removed: Set<String> = view.singleScreen ? ["Exportar historial…", "Créditos de la música…"] : []
        for (title, key, intent) in [("Acerca de Deep Work", "", ShellAction.about),
            ("Mostrar Deep Work", "0", .show), ("Pausar sesión", "p", .pause),
            ("Exportar historial…", "e", .exportHistory), ("Créditos de la música…", "", .credits),
            ("Abrir carpeta de datos", "", .revealData), ("Salir de Deep Work", "q", .quit)] where !removed.contains(title) {
            appMenu.addItem(ShellMenuItem(title, key: key) { [weak self] in self?.perform(intent) })
        }
        appMenu.insertItem(ShellMenuItem(settingsTitle, key: ",") { [weak self] in self?.showCalendarSettings() }, at: 1)
        // Keyboard entry into the notch, right under «Pausar sesión»; only while a session is open and the notch shows.
        let controls = ShellMenuItem("Controles del bloque", key: "b") { [weak self] in self?.focusNotch() }
        controls.keyEquivalentModifierMask = [.command, .shift]
        controls.enabledWhen = { [weak self] in self.map { $0.reading.snapshot().active != nil && $0.notchEnabled() } ?? false }
        if let pause = appMenu.items.firstIndex(where: { $0.title == "Pausar sesión" }) { appMenu.insertItem(controls, at: pause + 1) }
        let notch = ShellMenuItem("Contador en el notch") {}
        notch.invoke = { [weak self, weak notch] in
            self?.toggleNotch(); notch?.state = self?.notchEnabled() == true ? .on : .off
        }
        notch.state = notchEnabled() ? .on : .off; appMenu.insertItem(notch, at: 3)
        appMenu.insertItem(withTitle: "Ocultar Deep Work", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h", at: appMenu.items.count - 1)
        let editItem = NSMenuItem(); bar.addItem(editItem)
        let edit = NSMenu(title: "Edición"); editItem.submenu = edit
        edit.addItem(ShellMenuItem("Deshacer", key: "z") { [weak self] in
            if let text = self?.view.window?.firstResponder as? NSTextView { text.undoManager?.undo() }
            else if self?.undoAction != nil && self?.noticeUndoes == true { self?.undoNotice() } else { self?.perform(.undo) }
        })
        for (title, selector, key) in [("Cortar", "cut:", "x"), ("Copiar", "copy:", "c"),
            ("Pegar", "paste:", "v"), ("Seleccionar todo", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        if view.singleScreen {
            if let items = viewMenuItems?(), !items.isEmpty {
                let viewItem = NSMenuItem(); bar.addItem(viewItem)
                let menu = NSMenu(title: "Visualización"); viewItem.submenu = menu
                items.forEach(menu.addItem)
            }
            return bar
        }
        let navItem = NSMenuItem(); bar.addItem(navItem)
        let nav = NSMenu(title: "Vista"); navItem.submenu = nav
        for (index, title) in ["Sesión", "Historial", "Calendario"].enumerated() {
            nav.addItem(ShellMenuItem(title, key: String(index + 1)) { [weak self] in self?.navigate(ShellDestination(rawValue: index)!) })
        }
        return bar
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

import AppKit

extension ShellHost {
    @discardableResult public func handleKey(_ event: NSEvent, editingText: Bool = false, protectsSession: Bool = true) -> Bool {
        guard event.type == .keyDown, !event.isARepeat, event.modifierFlags.contains(.command),
              !event.modifierFlags.contains(.option) else { return false }
        guard view.modalContent() == nil else { return false }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if editingText && key == "z" { return false }
        if editingText && protectsSession && [".", "\r"].contains(key) { return false }
        switch key {
        case "\r": perform(.toggle)
        case "p": perform(.pause)
        case ".": guard reading.snapshot().active != nil else { return false }; perform(.finish)
        case "z": if undoAction != nil && noticeUndoes { undoNotice() } else { perform(.undo) }
        case "0": reopen()
        case "k": guard let onCommandK else { return false }; onCommandK()
        default: return false
        }
        return true
    }
    public func makeMenu() -> NSMenu {
        let bar = NSMenu()
        let appItem = NSMenuItem(); bar.addItem(appItem)
        let appMenu = NSMenu(title: "Deep Work"); appItem.submenu = appMenu
        for (title, key, intent) in [("Acerca de Deep Work", "", ShellAction.about),
            ("Mostrar Deep Work", "0", .show), ("Pausar sesión", "p", .pause),
            ("Abrir carpeta de datos", "", .revealData), ("Salir de Deep Work", "q", .quit)] {
            appMenu.addItem(ShellMenuItem(title, key: key) { [weak self] in self?.perform(intent) })
        }
        appMenu.insertItem(ShellMenuItem("Ajustes…", key: ",") { [weak self] in self?.showCalendarSettings() }, at: 1)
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
        if let items = viewMenuItems?(), !items.isEmpty {
            let viewItem = NSMenuItem(); bar.addItem(viewItem)
            let menu = NSMenu(title: "Visualización"); viewItem.submenu = menu
            items.forEach(menu.addItem)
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

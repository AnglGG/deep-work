import AppKit

extension CalendarScreen {
    func buildMenu() {
        menuButton.pullsDown = true
        menuButton.setAccessibilityLabel("Acciones del calendario")
        menuButton.addItem(withTitle:"···")
        for (key,title) in [("new","Nuevo bloque"),("register","Registrar trabajo…"),("calendars","Calendarios…"),("refresh","Actualizar")] {
            let item = NSMenuItem(title:title,action:#selector(menuAction(_:)),keyEquivalent:"")
            item.target = self; item.representedObject = key; menuButton.menu?.addItem(item)
        }
        addSubview(menuButton)
    }
    @objc func menuAction(_ item: NSMenuItem) {
        guard editor == nil, let key = item.representedObject as? String else { return }
        buttons[key]?.performClick(nil)
    }
}

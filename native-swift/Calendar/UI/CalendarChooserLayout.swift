import AppKit

extension CalendarChooser {
    func updateStatus() {
        guard let screen else { return }
        let permission = screen.controller.permission
        let text: String
        switch permission {
        case .unknown: text = "Sin conectar. Solicita acceso para elegir tus calendarios."
        case .denied: text = "Acceso denegado. En Ajustes del Sistema → Privacidad y seguridad → Calendarios, permite acceso completo a Deep Work. Después, pulsa Actualizar."
        case .restricted: text = "Acceso restringido por el sistema. Revisa las restricciones con quien administra el Mac y pulsa Actualizar."
        case .writeOnly: text = "Solo escritura. Permite acceso completo en Ajustes del Sistema → Privacidad y seguridad → Calendarios y pulsa Actualizar."
        case .fullAccess:
            if options.isEmpty { text = "Acceso permitido, sin calendarios. Añade uno en Calendario de macOS y pulsa Actualizar." }
            else if !options.contains(where: \.writable) { text = "Solo hay calendarios de lectura. Añade uno editable para guardar sesiones; puedes elegir los visibles." }
            else if screen.controller.settings.enabled && !options.contains(where: { $0.id == screen.controller.settings.destination && $0.writable }) { text = "El destino ya no está disponible. Elige un calendario editable y guarda los cambios." }
            else { text = screen.controller.settings.enabled ? "Conectado · acceso completo" : "Acceso completo · guardado desactivado" }
        }
        status.stringValue = requesting ? "Solicitando acceso…" : message.isEmpty ? text : message
        status.font = .systemFont(ofSize: 11); status.textColor = screen.style.muted
        buttons[1].title = permission == .unknown ? "Solicitar acceso" : "Actualizar"
        buttons[1].setAccessibilityLabel(buttons[1].title)
        buttons[1].handler = permission == .unknown ? { [weak self] in self?.requestAccess() } : { [weak self] in
            self?.captureDraft(); self?.message = ""; self?.reloadOptions()
        }
        buttons[1].isEnabled = !requesting; buttons[0].isEnabled = !requesting
        enabled.isEnabled = permission == .fullAccess || enabled.state == .on
        destination.isEnabled = permission == .fullAccess && options.contains(where: \.writable)
        needsDisplay = true
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateStatus() }
    override func layout() {
        super.layout()
        let width = bounds.width - 24
        enabled.frame = NSRect(x: 12, y: 38, width: width, height: 24)
        status.frame = NSRect(x: 12, y: 68, width: width, height: 64)
        destination.frame = NSRect(x: 12, y: 152, width: width, height: 28)
        scroll.frame = NSRect(x: 12, y: 206, width: width, height: max(28, bounds.height - 252))
        list.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: max(scroll.contentSize.height, CGFloat(visible.count * 28)))
        for (i, button) in visible.enumerated() {
            button.frame = NSRect(x: 0, y: list.bounds.height-CGFloat((i+1)*28), width: list.bounds.width, height: 24)
        }
        let widths: [CGFloat] = [76, 132, 76]
        var x: CGFloat = 12
        for (button, width) in zip(buttons, widths) {
            button.frame = NSRect(x: x, y: bounds.height-38, width: width, height: 28); x += width + 6
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let style = screen?.style else { return }
        style.background.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        style.line.setStroke(); NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8).stroke()
        style.text("Calendario", in: NSRect(x: 12, y: 12, width: bounds.width-24, height: 22), size: 16, weight: .medium)
        style.text("Destino de escritura", in: NSRect(x: 12, y: 134, width: bounds.width-24, height: 18), size: 11, color: style.muted)
        style.text("Calendarios visibles · lectura independiente", in: NSRect(x: 12, y: 186, width: bounds.width-24, height: 18), size: 11, color: style.muted)
    }
}

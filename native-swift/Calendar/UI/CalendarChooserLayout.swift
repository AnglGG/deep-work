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
        styleRows()
        needsDisplay = true
    }
    /// Calendar names in the text colour, «solo lectura» and «destino» muted after them.
    func styleRows() {
        guard let style = screen?.style else { return }
        for label in groups.map(\.label) { label.textColor = style.muted }
        for (option, button) in zip(options, visible) {
            let title = NSMutableAttributedString(string: option.title, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: style.foreground])
            let tag = option.id == draftDestination && option.writable ? "  destino" : option.writable ? "" : "  solo lectura"
            if !tag.isEmpty { title.append(NSAttributedString(string: tag, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: style.muted])) }
            button.attributedTitle = title
        }
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateStatus() }

    static let row: CGFloat = 26, heading: CGFloat = 30
    /// Lays out the account headings and checkboxes top-down in `list`; returns the height they need.
    func layoutRows(width: CGFloat) -> CGFloat {
        var y: CGFloat = 4
        var starts: [Int: NSTextField] = [:]
        for group in groups { starts[group.start] = group.label }
        for (index, button) in visible.enumerated() {
            if let label = starts[index] {
                if index > 0 { y += 8 }
                label.frame = NSRect(x: 4, y: y + 10, width: width - 8, height: 14); y += Self.heading
            }
            button.frame = NSRect(x: 4, y: y + 1, width: width - 8, height: Self.row - 2); y += Self.row
        }
        return y + 6
    }
    var visibleCount: Int { visible.filter { $0.state == .on }.count }

    override func layout() {
        super.layout()
        if wide { layoutWide() } else { layoutNarrow() }
    }
    private func layoutNarrow() {
        let width = bounds.width - 24
        enabled.frame = NSRect(x: 12, y: 38, width: width, height: 24)
        status.frame = NSRect(x: 12, y: 68, width: width, height: 64)
        destination.frame = NSRect(x: 12, y: 152, width: width, height: 28)
        scroll.frame = NSRect(x: 12, y: 206, width: width, height: max(28, bounds.height - 252))
        let needed = layoutRows(width: scroll.contentSize.width)
        list.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: max(scroll.contentSize.height, needed))
        let widths: [CGFloat] = [76, 132, 76]
        var x: CGFloat = 12
        for (button, width) in zip(buttons, widths) {
            button.frame = NSRect(x: x, y: bounds.height-38, width: width, height: 28); x += width + 6
        }
    }
    /// Two columns: on the left what is written and where, on the right the visible calendars by account.
    static let side: CGFloat = 300, margin: CGFloat = 28
    var listCard: NSRect {
        let x = Self.margin + Self.side + 28
        return NSRect(x: x, y: 64, width: bounds.width - x - Self.margin, height: bounds.height - 64 - Self.margin)
    }
    private func layoutWide() {
        let m = Self.margin, width = Self.side
        enabled.frame = NSRect(x: m, y: 92, width: width, height: 22)
        destination.frame = NSRect(x: m - 2, y: 150, width: width + 4, height: 28)
        status.frame = NSRect(x: m, y: 202, width: width, height: 64)
        let card = listCard.insetBy(dx: 1, dy: 1)
        scroll.frame = NSRect(x: card.minX + 10, y: card.minY + 6, width: card.width - 20, height: card.height - 12)
        let needed = layoutRows(width: scroll.contentSize.width)
        list.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: max(scroll.contentSize.height, needed))
        let widths: [CGFloat] = [84, 132, 84]
        var x = m
        for (button, w) in zip(buttons, widths) {
            button.frame = NSRect(x: x, y: bounds.height - m - 30, width: w, height: 30); x += w + 8
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let style = screen?.style else { return }
        if wide {
            // The tab sits on the popover's own background (no card of its own); only the list gets one.
            let m = Self.margin
            style.text("Calendarios", in: NSRect(x: m, y: 22, width: Self.side, height: 24), size: 18, weight: .semibold)
            style.text("Qué ves en Deep Work y dónde se guardan tus sesiones.", in: NSRect(x: m, y: 48, width: Self.side, height: 32), size: 12, color: style.muted, wrap: true)
            style.text("Destino de escritura", in: NSRect(x: m, y: 128, width: Self.side, height: 18), size: 11, color: style.muted, weight: .medium)
            let card = listCard
            style.text("Calendarios visibles", in: NSRect(x: card.minX, y: 28, width: card.width, height: 20), size: 13, weight: .semibold)
            let count = "\(visibleCount) de \(visible.count)"
            let countWidth = ceil((count as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width) + 2
            style.text(count, in: NSRect(x: card.maxX - countWidth - 4, y: 31, width: countWidth, height: 18), size: 11, color: style.muted)
            let shape = NSBezierPath(continuousRect: card.insetBy(dx: 0.5, dy: 0.5), radius: 10)
            style.soft.setFill(); shape.fill()
            style.line.setStroke(); shape.lineWidth = 1; shape.stroke()
            return
        }
        style.background.setFill(); NSBezierPath(continuousRect: bounds, radius: 8).fill()
        style.line.setStroke(); NSBezierPath(continuousRect: bounds.insetBy(dx: 0.5, dy: 0.5), radius: 8).stroke()
        style.text("Calendario", in: NSRect(x: 12, y: 12, width: bounds.width-24, height: 22), size: 16, weight: .medium)
        style.text("Destino de escritura", in: NSRect(x: 12, y: 134, width: bounds.width-24, height: 18), size: 11, color: style.muted)
        style.text("Calendarios visibles · \(visibleCount) de \(visible.count)", in: NSRect(x: 12, y: 186, width: bounds.width-24, height: 18), size: 11, color: style.muted)
    }
}

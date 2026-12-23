import AppKit

extension CalendarChooser {
    func updateStatus() {
        let permission = controller.permission
        let text: String
        switch permission {
        case .unknown: text = "Sin conectar. Solicita acceso para elegir tus calendarios."
        case .denied: text = "Acceso denegado. En Ajustes del Sistema → Privacidad y seguridad → Calendarios, permite acceso completo a Deep Work. Después, pulsa Actualizar."
        case .restricted: text = "Acceso restringido por el sistema. Revisa las restricciones con quien administra el Mac y pulsa Actualizar."
        case .writeOnly: text = "Solo escritura. Permite acceso completo en Ajustes del Sistema → Privacidad y seguridad → Calendarios y pulsa Actualizar."
        case .fullAccess:
            if options.isEmpty { text = "Acceso permitido, sin calendarios. Añade uno en Calendario de macOS y pulsa Actualizar." }
            else if !options.contains(where: \.writable) { text = "Solo hay calendarios de lectura. Añade uno editable para guardar sesiones; puedes elegir los visibles." }
            else if controller.settings.enabled && !options.contains(where: { $0.id == controller.settings.destination && $0.writable }) { text = "El destino ya no está disponible. Elige un calendario editable y guarda los cambios." }
            else { text = controller.settings.enabled ? "Conectado · acceso completo" : "Acceso completo · guardado desactivado" }
        }
        status.stringValue = requesting ? "Solicitando acceso…" : message.isEmpty ? text : message
        status.font = .systemFont(ofSize: 11); status.textColor = style.muted
        note?.textColor = style.muted
        buttons[1].title = permission == .unknown ? "Solicitar acceso" : "Actualizar"
        buttons[1].setAccessibilityLabel(buttons[1].title)
        buttons[1].handler = permission == .unknown ? { [weak self] in self?.requestAccess() } : { [weak self] in
            self?.captureDraft(); self?.message = ""; self?.reloadOptions()
        }
        buttons[1].isEnabled = !requesting; buttons[0].isEnabled = !requesting
        enabled.isEnabled = permission == .fullAccess || enabled.state == .on
        destination.isEnabled = permission == .fullAccess && options.contains(where: \.writable)
        styleRows()
        needsDisplay = true; if note != nil { needsLayout = true }
    }
    /// Height the note may add below the status (its wrapped text plus a gap), 0 without one.
    var noteHeight: CGFloat {
        guard let note else { return 0 }
        return ceil(note.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 296, height: 400)).height ?? 0) + 6
    }
    /// Calendar names in the text colour, «solo lectura» and «destino» muted after them.
    func styleRows() {
        for label in groups.map(\.label) { label.textColor = style.muted }
        for (option, button) in zip(options, visible) {
            let title = NSMutableAttributedString(string: option.title, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: style.foreground])
            let tag = option.id == draftDestination && option.writable ? "  destino" : option.writable ? "" : "  solo lectura"
            if !tag.isEmpty { title.append(NSAttributedString(string: tag, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: style.muted])) }
            button.attributedTitle = title
        }
        if let absentBox { absentBox.attributedTitle = NSAttributedString(string: absentBox.title, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: style.muted]) }
    }
    /// The popover follows the app's theme while it is open.
    func followAppearance() {
        style.dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); followAppearance(); updateStatus() }

    static let row: CGFloat = 26, heading: CGFloat = 30
    /// Lays out the account headings and checkboxes top-down in `list`; returns the height they need.
    func layoutRows(width: CGFloat) -> CGFloat {
        var y: CGFloat = 4
        var starts: [Int: NSTextField] = [:]
        for group in groups { starts[group.start] = group.label }
        for (index, button) in (visible + [absentBox].compactMap { $0 }).enumerated() {
            if let label = starts[index] {
                if index > 0 { y += 8 }
                label.frame = NSRect(x: 4, y: y + 10, width: width - 8, height: 14); y += Self.heading
            }
            button.frame = NSRect(x: 4, y: y + 1, width: width - 8, height: Self.row - 2); y += Self.row
        }
        return y + 6
    }
    var visibleCount: Int { visible.filter { $0.state == .on }.count }

    /// Two columns: on the left what is written and where, on the right the visible calendars by account.
    static let side: CGFloat = 300, margin: CGFloat = 28
    /// The list card hugs its rows (never an empty slab), up to the panel's height, where the list scrolls.
    var listCard: NSRect {
        let x = Self.margin + Self.side + 28, room = bounds.height - 64 - Self.margin
        return NSRect(x: x, y: 64, width: bounds.width - x - Self.margin, height: min(room, listRows.map { $0 + 14 } ?? room))
    }
    override func layout() {
        super.layout()
        let m = Self.margin, width = Self.side
        enabled.frame = NSRect(x: m, y: 92, width: width, height: 22)
        destination.frame = NSRect(x: m - 2, y: 150, width: width + 4, height: 28)
        status.frame = NSRect(x: m, y: 202, width: width, height: 64)
        if let note {
            // Under the status's own lines, in the left column.
            status.frame.size.height = ceil(status.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 64)).height ?? 64)
            note.frame = NSRect(x: m, y: status.frame.maxY + 8, width: width, height: noteHeight - 6)
        }
        listRows = nil
        var card = listCard.insetBy(dx: 1, dy: 1)
        scroll.frame = NSRect(x: card.minX + 10, y: card.minY + 6, width: card.width - 20, height: card.height - 12)
        let needed = layoutRows(width: scroll.contentSize.width)
        listRows = needed; card = listCard.insetBy(dx: 1, dy: 1)
        scroll.frame.size.height = card.height - 12
        needsDisplay = true
        list.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: max(scroll.contentSize.height, needed))
        var x = m
        for button in buttons {
            let size = button.intrinsicContentSize
            button.frame = NSRect(x: x, y: bounds.height - m - size.height, width: size.width, height: size.height); x += size.width + 8
        }
    }
    override func draw(_ dirtyRect: NSRect) {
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
        style.listCard.setFill(); shape.fill()
        style.line.setStroke(); shape.lineWidth = 1; shape.stroke()
    }
}

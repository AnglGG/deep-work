import AppKit

extension HistoryScreen {
    @discardableResult func label(_ title: String, y: CGFloat, height: CGFloat = 18,
                                 size: CGFloat = 11, muted: Bool = true) -> NSTextField {
        let field = HistoryStyle.label(title, size: size, dark: dark, muted: muted)
        field.frame = NSRect(x: 32, y: y, width: max(0, bounds.width - 64), height: height)
        content.addSubview(field); return field
    }
    @discardableResult func button(_ title: String, id: String, x: CGFloat = 32, y: CGFloat,
                                  width: CGFloat = 130, action: @escaping () -> Void) -> HistoryButton {
        let control = HistoryButton(title, id: id, action: action)
        control.dark = dark
        control.frame = NSRect(x: x, y: y, width: width, height: 28)
        content.addSubview(control); return control
    }
    func rebuild(_ snapshot: HistoryProgressSnapshot) {
        content.frame = NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        var y = buildProgress(snapshot)
        y = buildObjectives(snapshot, y: y + 20)
        label("Sesiones", y: y, muted: true).font = .systemFont(ofSize: 11, weight: .medium)
        y += 26
        let records = reading.records()
        let previousRows = content.subviews.compactMap { $0 as? HistoryRow }
        var currentRows: [HistoryRow] = []
        if records.isEmpty { label("Aquí aparecerán tus sesiones.", y: y + 10); y += 60 }
        if records.count > limit { label("Últimas \(limit) de \(records.count)", y: y); y += 24 }
        for record in records.prefix(limit) {
            let expanded = detailIDs.contains(record.id)
            let row = previousRows.first { $0.record == record && $0.dark == dark && $0.expanded == expanded
                && $0.timeZone == .current } ?? HistoryRow(record: record, dark: dark, expanded: expanded,
                edit: { [weak self] in self?.openEditor(record) },
                delete: { [weak self] in self?.remove(record.id) },
                kind: { [weak self] kind in self?.perform { _ = try self?.commands.edit(id: record.id, patch: HistoryPatch(kind: kind)) } },
                details: { [weak self] in
                    guard let self else { return }
                    if !self.detailIDs.insert(record.id).inserted { self.detailIDs.remove(record.id) }; self.refresh()
                })
            row.frame = NSRect(x: 32, y: y, width: max(0, bounds.width - 64), height: row.prepare(width: max(0, bounds.width - 64)))
            currentRows.append(row)
            if row.superview == nil { content.addSubview(row) }
            row.needsLayout = true; y += row.rowHeight
        }
        previousRows.filter { old in !currentRows.contains { $0 === old } }.forEach { $0.removeFromSuperview() }
        if records.count > limit {
            button("Ver anteriores", id: "history-more", y: y) { [weak self] in guard let self else { return }
                let previous = self.limit; self.limit += 20; self.refresh()
                if records.indices.contains(previous),
                   let control = self.findControl(NSUserInterfaceItemIdentifier("delete-" + records[previous].id), in: self.content) {
                    control.scrollToVisible(control.bounds); self.window?.makeFirstResponder(control)
                } }; y += 36
        }
        if !message.isEmpty { label(message, y: y, height: 36); y += 40 }
        if receipt != nil { button("Deshacer", id: "history-undo", y: y) { [weak self] in self?.undo() }; y += 36 }
        content.frame.size.height = max(bounds.height, y + 20)
    }
    func findControl(_ id: NSUserInterfaceItemIdentifier, in view: NSView) -> NSView? {
        if view.identifier == id { return view }
        for child in view.subviews { if let found = findControl(id, in: child) { return found } }
        return nil
    }
    func buildError() {
        label(message, y: 28, height: 44)
        button("Reintentar", id: "history-retry", y: 76) { [weak self] in self?.refresh() }
    }
    func remove(_ id: String) {
        if perform({ receipt = try commands.delete(id: id) }) {
            message = "Sesión eliminada."
            notice(message, { [weak self] in self?.undoLastChange() }); refresh()
        }
        if let undo = content.subviews.first(where: { $0.identifier?.rawValue == "history-undo" }) {
            undo.scrollToVisible(undo.bounds); window?.makeFirstResponder(undo)
        }
    }
    public func undoLastChange() { undo() }
    func undo() {
        guard let receipt else { return }
        if perform({ _ = try commands.undo(receipt); self.receipt = nil }) { notice("Deshecho.", nil) }
    }
}

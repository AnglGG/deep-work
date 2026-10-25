import AppKit

extension HistoryScreen {
    func openEditor(_ record: HistoryRecord) {
        guard editor == nil else { return }
        let editor = HistoryEditor(record: record, dark: dark,
            save: { [weak self] in self?.saveEditor() }, cancel: { [weak self] in self?.closeEditor() })
        self.editor = editor
        content.subviews.forEach { $0.removeFromSuperview() }
        editor.frame = NSRect(x: 32, y: 28, width: bounds.width - 64, height: 370)
        content.addSubview(editor); content.frame.size.height = max(bounds.height, 420)
        scroll.contentView.scroll(to: .zero)
        window?.makeFirstResponder(editor.objective)
    }
    func closeEditor() {
        let id = editor?.record.id
        editor = nil; refresh()
        if let id {
            let row = content.subviews.compactMap { $0 as? HistoryRow }.first { $0.record.id == id }
            window?.makeFirstResponder(row?.subviews.first { $0.identifier?.rawValue == "edit-" + id })
        }
    }
    func saveEditor() {
        guard let editor else { return }
        guard let minutes = Double(editor.minutes.stringValue), minutes.isFinite, minutes >= 0 else {
            editor.error.stringValue = "Revisa los minutos efectivos."; return
        }
        do {
            receipt = try commands.edit(id: editor.record.id, patch: HistoryPatch(objective: editor.objective.stringValue,
                note: editor.note.stringValue, kind: editor.kind.indexOfSelectedItem == 1 ? "shallow" : "deep",
                elapsedMs: editor.record.segments == nil ? minutes * 60000 : nil), expected: editor.record)
            changed(); notice("Guardado", { [weak self] in self?.undoLastChange() }, .information); closeEditor()
        } catch { editor.error.stringValue = "No se ha podido guardar. Inténtalo de nuevo." }
    }
}

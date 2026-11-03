import AppKit

extension SessionScreen {
    func buildActiveEditor() {
        add("edit-active", "Editar sesión") { [weak self] in self?.openActiveEditor() }
        buttons["edit-active"]?.capsule = true
        activeEditor.onSave = { [weak self] in self?.saveActiveEditor() }
        activeEditor.onCancel = { [weak self] in self?.closeActiveEditor() }
        addSubview(activeEditor)
    }
    func openActiveEditor() {
        guard let record = reading.snapshot().active else { return }
        editingActiveID = record.id
        activeEditor.objective.stringValue = record.objective
        activeEditor.note.stringValue = record.reviewDraft ?? record.result ?? ""
        activeEditor.kind.selectedSegment = record.kind == "shallow" ? 1 : 0
        activeEditor.error.stringValue = ""
        activeEditor.save.isEnabled = true
        activeEditor.isHidden = false
        refresh()
        window?.makeFirstResponder(activeEditor.objective)
    }
    func saveActiveEditor() {
        guard let id = editingActiveID else { return }
        do {
            try commands.editActive(recordID: id, objective: activeEditor.objective.stringValue,
                kind: activeEditor.kind.selectedSegment == 1 ? "shallow" : "deep", note: activeEditor.note.stringValue)
            closeActiveEditor()
        } catch { activeEditor.error.stringValue = "No se ha podido guardar. Inténtalo de nuevo." }
    }
    func closeActiveEditor() {
        editingActiveID = nil; activeEditor.isHidden = true
        refresh()
        window?.makeFirstResponder(buttons["edit-active"])
    }
}

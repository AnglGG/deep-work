import AppKit

extension SessionScreen {
    func buildCompletionControls() {
        add("undo", "Deshacer") { [weak self] in
            guard let self, let id = completionID else { return }
            do {
                try commands.undoFinish(recordID: id)
                completionID = nil
                message = ""
            } catch { message = "No se ha podido guardar. Mantén la app abierta." }
            refresh()
        }
        add("note", "Añadir nota") { [weak self] in
            guard let self, let id = completionID else { return }
            note.stringValue = reading.records().first(where: { $0.id == id })?.result ?? ""
            note.isHidden = false
            buttons["save-note"]?.isHidden = false
            buttons["cancel-note"]?.isHidden = false
            window?.makeFirstResponder(note)
        }
        add("save-note", "Guardar nota") { [weak self] in
            guard let self, let id = completionID else { return }
            do {
                try commands.updateNote(recordID: id, note: note.stringValue)
                note.isHidden = true
                refresh()
            } catch {
                message = "No se ha podido guardar. Mantén la app abierta."
                refresh()
            }
        }
        add("cancel-note", "Cancelar") { [weak self] in
            self?.note.isHidden = true
            self?.refresh()
        }
        for key in ["undo", "note", "save-note", "cancel-note"] {
            buttons[key]?.isHidden = true
            buttons[key]?.capsule = true
        }
        note.isHidden = true
        note.setAccessibilityLabel("Nota de la sesión")
        addSubview(note)
    }
    func refreshCompletion() {
        for key in ["undo", "note"] { buttons[key]?.isHidden = completionID == nil || !note.isHidden }
        for key in ["save-note", "cancel-note"] { buttons[key]?.isHidden = note.isHidden }
    }
    func layoutCompletion() {
        let y = bounds.height - 32
        buttons["undo"]?.frame = NSRect(x: bounds.midX + 20, y: y, width: 72, height: 28)
        buttons["note"]?.frame = NSRect(x: bounds.midX + 96, y: y, width: 86, height: 28)
        note.frame = NSRect(x: bounds.midX - 145, y: y - 78, width: 290, height: 44)
        buttons["save-note"]?.frame = NSRect(x: bounds.midX - 105, y: y - 32, width: 110, height: 28)
        buttons["cancel-note"]?.frame = NSRect(x: bounds.midX + 10, y: y - 32, width: 80, height: 28)
    }
}

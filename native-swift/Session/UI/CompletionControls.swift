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
        add("note", "Editar sesión") { [weak self] in
            guard let self, let id = completionID else { return }
            note.stringValue = reading.records().first(where: { $0.id == id })?.result ?? ""
            note.isHidden = false
            buttons["save-note"]?.isHidden = false
            buttons["cancel-note"]?.isHidden = false
            refresh()
            window?.makeFirstResponder(note)
        }
        add("save-note", "Guardar nota") { [weak self] in
            guard let self, let id = completionID else { return }
            do {
                try commands.updateNote(recordID: id, note: note.stringValue)
                closeNote()
            } catch {
                message = "No se ha podido guardar. Mantén la app abierta."
                refresh()
            }
        }
        add("cancel-note", "Cancelar") { [weak self] in
            self?.closeNote()
        }
        for key in ["undo", "note", "save-note", "cancel-note"] {
            buttons[key]?.isHidden = true
            buttons[key]?.capsule = true
        }
        note.isHidden = true
        note.setAccessibilityLabel("Nota de la sesión")
        addSubview(note)
    }
    func closeNote() {
        let restoreFocus = window?.firstResponder === note.currentEditor()
        note.isHidden = true
        refresh()
        if restoreFocus { window?.makeFirstResponder(buttons["note"]) }
    }
    func refreshCompletion() {
        note.dark = dark
        buttons["save-note"]?.emphasized = true
        note.textColor = SessionStyle.color(dark ? 0.929 : 0.086)
        if !note.isHidden { buttons["start"]?.isHidden = true }
        for key in ["undo", "note"] { buttons[key]?.isHidden = completionID == nil || !note.isHidden }
        for key in ["save-note", "cancel-note"] { buttons[key]?.isHidden = note.isHidden }
    }
    func layoutCompletion() {
        let y = bounds.height - 32
        buttons["undo"]?.frame = NSRect(x: bounds.midX + 20, y: y, width: 72, height: 28)
        buttons["note"]?.frame = NSRect(x: bounds.midX + 96, y: y, width: 86, height: 28)
        let compact = bounds.height <= 580
        let editorY = chrome == .shellOwned ? bounds.height - (compact ? 80 : 88) - 28 : y
        note.frame = NSRect(x: bounds.midX - 145, y: editorY - (compact ? 69 : 78), width: 290, height: 44)
        buttons["save-note"]?.frame = NSRect(x: bounds.midX - 105, y: editorY - (compact ? 21 : 32), width: 110, height: 28)
        buttons["cancel-note"]?.frame = NSRect(x: bounds.midX + 10, y: editorY - (compact ? 21 : 32), width: 80, height: 28)
    }
}

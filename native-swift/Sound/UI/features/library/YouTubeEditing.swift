import AppKit

extension YouTubeRow {
    func controlTextDidBeginEditing(_ notification: Notification) {
        if let field = notification.object as? NSTextField { SoundField.themeEditor(field) }
    }
    @objc func beginRename() {
        subtitle.isHidden = true; detail.isHidden = true
        edit.stringValue = select.title; edit.isHidden = false
        select.isHidden = true; actions.isHidden = true; rename.isHidden = true; remove.isHidden = true
        save.isHidden = false; cancel.isHidden = false; onEditingChange?()
        window?.makeFirstResponder(edit); edit.selectText(nil)
        if let editor = edit.currentEditor() as? NSTextView {
            editor.isHorizontallyResizable = true; editor.textContainer?.widthTracksTextView = false
            editor.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: 24)
        }
    }
    @objc func commitRename() {
        do { try controller.rename(id, title: edit.stringValue); finishRename() }
        catch { controller.report(error); window?.makeFirstResponder(edit) }
    }
    @objc func cancelRename() { finishRename() }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) { finishRename(); return true }
        guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        commitRename(); return true
    }
    func finishRename() {
        expanded = false; edit.isHidden = true; select.isHidden = false; actions.isHidden = false
        detail.isHidden = true
        subtitle.isHidden = false; save.isHidden = true; cancel.isHidden = true; onEditingChange?()
        window?.makeFirstResponder(actions)
    }
}

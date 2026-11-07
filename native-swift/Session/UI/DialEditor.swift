import AppKit

extension NativeDial {
    func edit() {
        guard !active, !stopwatch, !prepared else { return }
        changingEditorFocus = true
        defer { changingEditorFocus = false }
        editor.stringValue = String(minutes)
        editor.isHidden = false
        window?.makeFirstResponder(editor)
        editor.selectText(nil)
        selectionObserver = NotificationCenter.default.addObserver(forName: NSTextView.didChangeSelectionNotification,
            object: editor.currentEditor(), queue: .main) { [weak self] _ in self?.needsDisplay = true }
        needsDisplay = true
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            endEditing()
            return true
        }
        if selector == #selector(NSResponder.moveUp(_:)) || selector == #selector(NSResponder.moveDown(_:)) {
            let direction = selector == #selector(NSResponder.moveUp(_:)) ? 1 : -1
            let step = NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? 5 : 1
            editor.stringValue = String(min(1440, max(1, (Int(editor.stringValue) ?? minutes) + direction * step)))
            editor.selectText(nil)
            needsDisplay = true
            return true
        }
        if selector == #selector(NSResponder.insertNewline(_:)) {
            finishEditing(restoreFocus: true)
            return true
        }
        return false
    }
    func controlTextDidEndEditing(_ notification: Notification) {
        guard !editor.isHidden, !changingEditorFocus else { return }
        finishEditing(restoreFocus: window?.firstResponder === editor.currentEditor())
    }
    func finishEditing(restoreFocus: Bool) {
        let value = DurationRules.parse(editor.stringValue)
        endEditing(restoreFocus: restoreFocus)
        // Confirming before the next frame is drawn still changes in place, like any typed duration.
        if let value { changeInPlace(value) } else { invalidDuration?() }
    }
    func endEditing(restoreFocus: Bool = true) {
        if let selectionObserver { NotificationCenter.default.removeObserver(selectionObserver) }
        selectionObserver = nil
        editor.isHidden = true
        needsDisplay = true
        if restoreFocus { window?.makeFirstResponder(self) }
    }
    func controlTextDidChange(_ notification: Notification) {
        let filtered = String(editor.stringValue.filter { $0.isASCII && $0.isNumber }.prefix(4))
        if editor.stringValue != filtered { editor.stringValue = filtered }
        needsDisplay = true
    }
}

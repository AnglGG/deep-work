import AppKit

extension NativeDial {
    func edit() {
        guard !active else { return }
        editor.stringValue = String(minutes)
        editor.isHidden = false
        window?.makeFirstResponder(editor)
        editor.selectText(nil)
        (editor.currentEditor() as? NSTextView)?.insertionPointColor = .clear
        selectionObserver = NotificationCenter.default.addObserver(forName: NSTextView.didChangeSelectionNotification,
            object: editor.currentEditor(), queue: .main) { [weak self] _ in self?.needsDisplay = true }
        needsDisplay = true
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            endEditing()
            return true
        }
        if selector == #selector(NSResponder.insertNewline(_:)) {
            guard let value = DurationRules.parse(editor.stringValue) else { return true }
            changed?(value)
            endEditing()
            return true
        }
        return false
    }
    func endEditing() {
        if let selectionObserver { NotificationCenter.default.removeObserver(selectionObserver) }
        selectionObserver = nil
        editor.isHidden = true
        needsDisplay = true
        window?.makeFirstResponder(self)
    }
    func controlTextDidChange(_ notification: Notification) {
        let filtered = String(editor.stringValue.filter { $0.isASCII && $0.isNumber }.prefix(4))
        if editor.stringValue != filtered { editor.stringValue = filtered }
        needsDisplay = true
    }
}

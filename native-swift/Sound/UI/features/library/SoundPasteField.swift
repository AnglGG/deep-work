import AppKit

@MainActor final class SoundPasteField: SoundField, NSTextFieldDelegate {
    override init(frame: NSRect) {
        super.init(frame: frame)
        usesSingleLineMode = false; cell?.wraps = true; cell?.isScrollable = false; delegate = self
    }
    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
    func controlTextDidBeginEditing(_ notification: Notification) {
        SoundField.themeEditor(self)
        guard let editor = currentEditor() as? NSTextView else { return }
        editor.isHorizontallyResizable = false; editor.isVerticallyResizable = true
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.containerSize = NSSize(width: bounds.width, height: CGFloat.greatestFiniteMagnitude)
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
            textView.insertNewlineIgnoringFieldEditor(nil); stringValue = textView.string
        } else { _ = sendAction(action, to: target) }
        return true
    }
    var pasteText: () -> String = { "" }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "v" {
            let text = pasteText()
            if let editor = currentEditor() as? NSTextView {
                editor.insertText(text, replacementRange: editor.selectedRange())
                stringValue = editor.string
            } else { stringValue += text }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

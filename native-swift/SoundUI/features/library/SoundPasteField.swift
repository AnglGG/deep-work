import AppKit

@MainActor final class SoundPasteField: NSTextField {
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

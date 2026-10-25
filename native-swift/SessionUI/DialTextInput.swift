import AppKit

// Native input/selection stays intact; Metal draws the digits, selection and caret once.
final class DialTextEditor: NSTextView {
    override func draw(_ dirtyRect: NSRect) {}
    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {}
}

final class DialEditorCell: NSTextFieldCell {
    private let input = DialTextEditor(frame: .zero)
    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        input.isFieldEditor = true
        input.isRichText = false
        return input
    }
}

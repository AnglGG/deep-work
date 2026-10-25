import AppKit

/// Keeps native text editing and selection, with the same monochrome focus as the app.
final class CalendarTextField: NSTextField, NSTextFieldDelegate {
    init() {
        super.init(frame: .zero)
        cell = CalendarTextCell(textCell: "")
        isEditable = true; isSelectable = true; isBezeled = false; drawsBackground = false
        focusRingType = .none; delegate = self
    }
    required init?(coder: NSCoder) { fatalError() }
    private var dark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
    override func draw(_ dirtyRect: NSRect) {
        let style = CalendarStyle(dark: dark)
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        style.soft.setFill(); path.fill()
        if let editor = currentEditor(), window?.firstResponder === editor {
            style.foreground.withAlphaComponent(0.75).setStroke(); path.lineWidth = 1.5; path.stroke()
        }
        super.draw(dirtyRect)
    }
    func controlTextDidBeginEditing(_ notification: Notification) {
        styleEditor()
    }
    func styleEditor(_ supplied: NSTextView? = nil) {
        if let editor = supplied ?? currentEditor() as? NSTextView {
            editor.selectedTextAttributes = [.backgroundColor: Self.selectionBackground, .foregroundColor: NSColor.labelColor]
            editor.insertionPointColor = .labelColor
        }
        needsDisplay = true
    }
    private static let selectionBackground = NSColor(name: nil) { appearance in
        NSColor(white: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 0.38 : 0.75, alpha: 1)
    }
    func controlTextDidEndEditing(_ notification: Notification) { needsDisplay = true }
}

extension CalendarEditor {
    func controlTextDidBeginEditing(_ notification: Notification) {
        (notification.object as? CalendarTextField)?.styleEditor()
    }
}

private final class CalendarTextCell: NSTextFieldCell {
    override func select(withFrame rect: NSRect, in view: NSView, editor: NSText, delegate: Any?, start: Int, length: Int) {
        super.select(withFrame: rect, in: view, editor: editor, delegate: delegate, start: start, length: length)
        (view as? CalendarTextField)?.styleEditor(editor as? NSTextView)
    }
    override func edit(withFrame rect: NSRect, in view: NSView, editor: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: rect, in: view, editor: editor, delegate: delegate, event: event)
        (view as? CalendarTextField)?.styleEditor(editor as? NSTextView)
    }
}

import AppKit

@MainActor class SoundField: NSTextField {
    override init(frame: NSRect) { super.init(frame: frame); focusRingType = .none }
    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let editor = currentEditor(), window?.firstResponder === editor {
            NSColor.labelColor.setStroke()
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4)
            path.lineWidth = 1.5; path.stroke()
        }
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance(); Self.themeEditor(self); needsDisplay = true
    }
    static func themeEditor(_ field: NSTextField) {
        guard let editor = field.currentEditor() as? NSTextView else { return }
        let dark = field.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        editor.selectedTextAttributes = [.backgroundColor: NSColor(white: dark ? 0.38 : 0.75, alpha: 1),
                                         .foregroundColor: NSColor.labelColor]
        editor.insertionPointColor = .labelColor
    }
}

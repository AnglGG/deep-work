import AppKit

/// «Hablar», beside «Nueva tarea»: a small disc of his amber.
final class TaskMic: NSButton {
    static let side: CGFloat = 26
    var press: () -> Void = {}
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side))
        isBordered = false; imagePosition = .imageOnly; wantsLayer = true; layer?.cornerRadius = Self.side / 2; isHidden = true
        layer?.backgroundColor = Theme.warnText.cgColor; contentTintColor = Theme.black
        image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
        toolTip = "Apuntar hablando"; setAccessibilityLabel("Apuntar hablando"); target = self; action = #selector(pressed)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func pressed() { press() }
}

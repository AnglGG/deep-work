import AppKit
import MotionSystem

/// The microphone of the field: a disc of his amber. While it listens, a square that ends it.
final class CaptureMic: NSButton {
    static let side: CGFloat = 32
    private let press: () -> Void
    var on = false { didSet { if on != oldValue { show() } } }
    init(_ press: @escaping () -> Void) {
        self.press = press; super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side))
        isBordered = false; imagePosition = .imageOnly; wantsLayer = true; layer?.cornerRadius = Self.side / 2; target = self; action = #selector(pressed); show()
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func pressed() { press() }
    private func show() {
        layer?.backgroundColor = Theme.warnText.cgColor; contentTintColor = Theme.black
        image = NSImage(systemSymbolName: on ? "stop.fill" : "mic.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: on ? 12 : 15, weight: .semibold))
        let words = on ? "Terminar" : "Hablar"; toolTip = words; setAccessibilityLabel(words)
    }
}

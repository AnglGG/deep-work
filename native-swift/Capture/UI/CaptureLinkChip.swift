import AppKit
import MotionSystem

/// The page, file or message that goes with the task: the system's button with its title and a ✕ that takes it off.
final class CaptureLinkChip: SpokenButton {
    var link: CaptureLink? { didSet { describe() } }
    private let remove: () -> Void
    /// Only its icon and ✕, when the project leaves no room.
    static let least: CGFloat = 54
    private static let cross: CGFloat = 30

    init(remove: @escaping () -> Void) {
        self.remove = remove
        super.init(frame: .zero)
        bezelStyle = .push; controlSize = .large; font = .systemFont(ofSize: NSFont.systemFontSize(for: .large))
        image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(hierarchicalColor: .secondaryLabelColor))
        imagePosition = .imageTrailing; lineBreakMode = .byTruncatingTail
        target = self; action = #selector(clicked)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { let size = super.intrinsicContentSize; return NSSize(width: min(290, size.width), height: size.height) }
    override var acceptsFirstResponder: Bool { false }
    private func describe() {
        let name = link?.url.hasPrefix("file:") == true ? "doc" : link?.url.hasPrefix("message:") == true ? "envelope" : "link", text = NSMutableAttributedString()
        if let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
            let mark = NSTextAttachment(); mark.image = symbol
            text.append(NSAttributedString(attachment: mark)); text.append(NSAttributedString(string: " "))
        }
        text.append(NSAttributedString(string: link?.title ?? ""))
        text.addAttribute(.font, value: font!, range: NSRange(location: 0, length: text.length))
        attributedTitle = text
        toolTip = link.map { $0.title + "\n" + $0.url + "\n⌘L lo quita" }
        setAccessibilityLabel("Quitar el enlace " + (link?.title ?? ""))
        invalidateIntrinsicContentSize()
    }
    /// The ✕ and its margin; the title only shows what it is.
    var crossFrame: NSRect { NSRect(x: bounds.width - Self.cross, y: 0, width: Self.cross, height: bounds.height) }
    override func mouseDown(with event: NSEvent) { if crossFrame.contains(convert(event.locationInWindow, from: nil)) { super.mouseDown(with: event) } }
    @objc private func clicked() { remove() }
}

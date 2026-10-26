import AppKit

@MainActor final class SoundSwitch: NSButton {
    override func accessibilityValue() -> Any? { NSNumber(value: state == .on) }
    override func draw(_ dirtyRect: NSRect) {
        SoundFocus.draw(self)
        let color: NSColor = isEnabled ? .labelColor : .tertiaryLabelColor
        let paragraph = NSMutableParagraphStyle(); paragraph.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: color, .paragraphStyle: paragraph]
        let width = max(0, bounds.width - 44)
        let height = (title as NSString).boundingRect(with: NSSize(width: width, height: 40), options: .usesLineFragmentOrigin, attributes: attributes).height
        (title as NSString).draw(with: NSRect(x: 0, y: (bounds.height - height) / 2, width: width, height: height), options: .usesLineFragmentOrigin, attributes: attributes)
        let rect = NSRect(x: bounds.width - 30, y: bounds.midY - 9, width: 30, height: 18)
        (state == .on ? NSColor.labelColor : NSColor.separatorColor).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).fill()
        NSColor.windowBackgroundColor.setFill()
        NSBezierPath(ovalIn: NSRect(x: rect.minX + (state == .on ? 16 : 2), y: rect.minY + 2, width: 14, height: 14)).fill()
    }
}

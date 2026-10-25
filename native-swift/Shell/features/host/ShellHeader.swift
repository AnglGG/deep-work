import AppKit

final class ShellHeader: NSView {
    weak var shell: ShellHostView?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    private func duration(_ minutes: Int, compact: Bool = false) -> String {
        if compact { return minutes < 60 ? "\(minutes) min" : "\(minutes/60)h" + (minutes % 60 == 0 ? "" : String(format:"%02d",minutes % 60)) }
        guard minutes >= 60 else { return "\(minutes) min" }
        return "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : String(format: " %02d min", minutes % 60))
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let shell else { return }
        let compact = shell.bounds.height <= 580
        let muted = ShellStyle.gray(shell.dark ? 0.667 : 0.38)
        let width: CGFloat = compact ? 190 : 208
        let summaryWidth = bounds.width - 72 - width - 40
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.minimumLineHeight = compact ? 12 : 16.5
        paragraph.maximumLineHeight = paragraph.minimumLineHeight
        let text = "Hoy \(duration(shell.deepTotal,compact:compact)) profundo\n\(duration(shell.total,compact:compact)) total"
        let readout = NSMutableAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: muted, .paragraphStyle: paragraph])
        let deepRange = (text as NSString).range(of: "\(duration(shell.deepTotal,compact:compact)) profundo")
        readout.addAttributes([.foregroundColor: ShellStyle.gray(shell.dark ? 0.929 : 0.086),
            .font: NSFont.systemFont(ofSize: 11, weight: .medium)], range: deepRange)
        readout.draw(with: NSRect(x: 32, y: compact ? 0 : 10, width: summaryWidth, height: bounds.height),
            options: [.usesLineFragmentOrigin])
        setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel(text)
        ShellStyle.gray(shell.dark ? 0.114 : 0.937).setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.width - 72 - width, y: compact ? 2 : 10, width: width, height: 32), xRadius: 16, yRadius: 16).fill()
    }
}

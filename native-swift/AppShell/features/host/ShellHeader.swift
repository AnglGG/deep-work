import AppKit

final class ShellHeader: NSView {
    weak var shell: ShellHostView?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    private func duration(_ minutes: Int) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        return "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : String(format: " %02d min", minutes % 60))
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let shell else { return }
        let compact = shell.bounds.height <= 580
        let muted = ShellStyle.gray(shell.dark ? 0.667 : 0.38)
        let width: CGFloat = compact ? 190 : 208
        let summaryWidth = bounds.width - 72 - width - 40
        ShellStyle.text("Hoy \(duration(shell.deepTotal)) profundo", rect: NSRect(x: 32, y: compact ? 3 : 11, width: summaryWidth, height: 17), size: 11, color: muted)
        ShellStyle.text("\(duration(shell.total)) total", rect: NSRect(x: 32, y: compact ? 20 : 28, width: summaryWidth, height: 17), size: 11, color: muted)
        ShellStyle.gray(shell.dark ? 0.114 : 0.937).setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.width - 72 - width, y: compact ? 2 : 10, width: width, height: 32), xRadius: 16, yRadius: 16).fill()
    }
}

import AppKit

final class ShellHeader: NSView {
    weak var shell: ShellHostView?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let shell else { return }
        let compact = shell.bounds.height <= 580
        let muted = ShellStyle.gray(shell.dark ? 0.667 : 0.38)
        ShellStyle.text("Hoy \(shell.deepTotal) min profundo", rect: NSRect(x: 32, y: compact ? 3 : 11, width: 170, height: 17), size: 11, color: muted)
        ShellStyle.text("\(shell.total) min total", rect: NSRect(x: 32, y: compact ? 20 : 28, width: 170, height: 17), size: 11, color: muted)
        let width: CGFloat = compact ? 190 : 208
        ShellStyle.gray(shell.dark ? 0.114 : 0.937).setFill()
        NSBezierPath(roundedRect: NSRect(x: bounds.width - 72 - width, y: compact ? 2 : 10, width: width, height: 32), xRadius: 16, yRadius: 16).fill()
    }
}

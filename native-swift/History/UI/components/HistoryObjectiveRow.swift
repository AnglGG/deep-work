import AppKit

final class HistoryObjectiveRow: NSView {
    let value: HistoryObjectiveProgress
    let dark: Bool
    let disclosure: Bool?
    override var isFlipped: Bool { true }
    init(value: HistoryObjectiveProgress, dark: Bool, disclosure: Bool? = nil) {
        self.value = value; self.dark = dark; self.disclosure = disclosure; super.init(frame: .zero)
        setAccessibilityElement(true); setAccessibilityRole(.staticText)
        setAccessibilityLabel(value.name + ": " + HistoryStyle.duration(value.totalMs) + "; " + HistoryStyle.breakdown(deep: value.deepMs, shallow: value.shallowMs))
        toolTip = value.name
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.setShouldSmoothFonts(false)
        let font = NSFont.systemFont(ofSize: 12)
        let duration = HistoryStyle.duration(value.totalMs)
        let durationWidth = (duration as NSString).size(withAttributes: [.font: font]).width
        let foreground = HistoryStyle.foreground(dark), muted = HistoryStyle.muted(dark)
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        ((disclosure.map { $0 ? "▾ " : "▸ " } ?? "") + value.name as NSString).draw(in: NSRect(x: 0, y: 8, width: max(0, bounds.width - 72 - durationWidth), height: 18),
            withAttributes: [.font: font, .foregroundColor: foreground, .paragraphStyle: style])
        let right = NSMutableParagraphStyle(); right.alignment = .right
        (duration as NSString).draw(in: NSRect(x: bounds.width - 60 - durationWidth, y: 8, width: durationWidth, height: 18),
            withAttributes: [.font: font, .foregroundColor: foreground, .paragraphStyle: right])
        let percent = NumberFormatter(); percent.locale = Locale(identifier: "es"); percent.maximumFractionDigits = 1
        ((percent.string(from: NSNumber(value: value.percent))! + " %") as NSString).draw(in: NSRect(x: bounds.width - 48, y: 8, width: 48, height: 18),
            withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: muted, .paragraphStyle: right])
        HistoryStyle.color(dark ? 0.2 : 0.902).setFill(); NSBezierPath(roundedRect: NSRect(x: 0, y: 30, width: bounds.width, height: 2), xRadius: 2, yRadius: 2).fill()
        muted.setFill(); NSBezierPath(roundedRect: NSRect(x: 0, y: 30, width: bounds.width * value.percent / 100, height: 2), xRadius: 2, yRadius: 2).fill()
        (HistoryStyle.breakdown(deep: value.deepMs, shallow: value.shallowMs) as NSString).draw(at: NSPoint(x: 0, y: 37),
            withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: muted])
    }
}

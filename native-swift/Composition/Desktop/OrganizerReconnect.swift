import AppKit
import MotionSystem

/// Reconectar: the popover under «Reconectar Google» — why Google cut access, since when the events are not
/// updated, «Reconectar» (the OAuth flow in the browser) and «Ahora no». 300 px, arrow centred on the pill.
final class OrganizerReconnect: NSView {
    static let width: CGFloat = 300, shadow: CGFloat = 24
    /// «ayer a las 23:10»; nil when there was no good read in this run.
    var since: String? { didSet { needsLayout = true; needsDisplay = true } }
    let reconnect = OrganizerButton("Reconectar", kind: .primary)
    let later = OrganizerButton("Ahora no", kind: .plain)
    static let title = "Google necesita volver a entrar"
    static let foot = "Se abre Google en tu navegador; al volver, se sincroniza solo."
    var body: String {
        "Mientras la app está en modo de prueba, Google corta el acceso cada 7 días. Tus eventos siguen aquí, pero sin actualizar"
            + (since.map { " desde " + $0 + "." } ?? ".")
    }
    override var isFlipped: Bool { true }
    var box: NSRect { NSRect(x: Self.shadow, y: Self.shadow, width: Self.width, height: bounds.height - 2 * Self.shadow) }
    static let bodyFont = OrganizerStyle.font(12), footFont = OrganizerStyle.font(11), titleFont = OrganizerStyle.font(13, .semibold)
    private var textWidth: CGFloat { Self.width - 32 }
    private func paragraph(_ text: String, _ font: NSFont, lineHeight: CGFloat) -> (NSAttributedString, CGFloat) {
        let style = NSMutableParagraphStyle(); style.minimumLineHeight = lineHeight; style.maximumLineHeight = lineHeight
        let value = NSAttributedString(string: text, attributes: [.font: font, .paragraphStyle: style])
        let height = value.boundingRect(with: NSSize(width: textWidth, height: 1000), options: [.usesLineFragmentOrigin]).height
        return (value, ceil(height))
    }
    /// 14 padding, title, 10 gap, body (1.5), 10, buttons, 10, foot (11 px), 14.
    var height: CGFloat {
        let title = OrganizerStyle.lineHeight(Self.titleFont), body = paragraph(body, Self.bodyFont, lineHeight: 18).1
        let foot = paragraph(Self.foot, Self.footFont, lineHeight: 15).1
        return 14 + title + 10 + body + 10 + reconnect.visualSize.height + 10 + foot + 14 + 2 * Self.shadow
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        for button in [reconnect, later] { addSubview(button) }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Reconectar Google")
    }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityValue() -> Any? { Self.title + ". " + body }
    override func accessibilityChildren() -> [Any]? { [reconnect, later] }
    override func hitTest(_ point: NSPoint) -> NSView? { box.contains(convert(point, from: superview)) ? super.hitTest(point) : nil }
    override func layout() {
        super.layout()
        let top = box.minY + 14 + OrganizerStyle.lineHeight(Self.titleFont) + 10 + paragraph(body, Self.bodyFont, lineHeight: 18).1 + 10
        let primary = reconnect.visualSize, plain = later.visualSize
        reconnect.frame = NSRect(x: box.minX + 16, y: top, width: primary.width, height: primary.height)
        later.frame = NSRect(x: reconnect.frame.maxX + 8, y: top + (primary.height - plain.height) / 2, width: plain.width, height: plain.height)
    }
    override func draw(_ dirtyRect: NSRect) {
        let box = self.box
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: box.midX - 8, y: box.minY + 1)); arrow.line(to: NSPoint(x: box.midX, y: box.minY - 7)); arrow.line(to: NSPoint(x: box.midX + 8, y: box.minY + 1)); arrow.close()
        let shape = NSBezierPath(continuousRect: box, radius: 10); shape.append(arrow)
        Theme.drawPopover(shape)
        var y = box.minY + 14
        OrganizerStyle.draw(Self.title, in: NSRect(x: box.minX + 16, y: y, width: textWidth, height: OrganizerStyle.lineHeight(Self.titleFont)), font: Self.titleFont, color: Theme.text, x: box.minX + 16)
        y += OrganizerStyle.lineHeight(Self.titleFont) + 10
        let (text, height) = paragraph(body, Self.bodyFont, lineHeight: 18)
        let colored = NSMutableAttributedString(attributedString: text); colored.addAttribute(.foregroundColor, value: Theme.text2, range: NSRange(location: 0, length: colored.length))
        colored.draw(with: NSRect(x: box.minX + 16, y: y, width: textWidth, height: height), options: [.usesLineFragmentOrigin])
        let footTop = reconnect.frame.maxY + 10
        let (foot, footHeight) = paragraph(Self.foot, Self.footFont, lineHeight: 15)
        let muted = NSMutableAttributedString(attributedString: foot); muted.addAttribute(.foregroundColor, value: Theme.muted, range: NSRange(location: 0, length: muted.length))
        muted.draw(with: NSRect(x: box.minX + 16, y: footTop, width: textWidth, height: footHeight), options: [.usesLineFragmentOrigin])
    }
}

extension DesktopOrganizer {
    func connectReconnect() {
        screen.reconnectBox.reconnect.handler = { [weak self] in self?.reconnectGoogle() }
        screen.onNotice = { [weak self] notice in
            guard let self else { return }
            if case .drift = notice { openDrift(); return }
            guard notice == .reconnect || notice == .opening else { return }
            screen.reconnectBox.since = googleUpdated.map(sinceText)
        }
    }
    /// «hoy a las 9:05», «ayer a las 23:10», «el 3 de noviembre a las 18:00».
    func sinceText(_ date: Date) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "H:mm"
        let time = formatter.string(from: date)
        if calendar.isDate(date, inSameDayAs: now()) { return "hoy a las " + time }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now()), calendar.isDate(date, inSameDayAs: yesterday) { return "ayer a las " + time }
        formatter.dateFormat = "d 'de' MMMM"
        return "el " + formatter.string(from: date) + " a las " + time
    }
    /// «Reconectar»: Google's OAuth flow in Ángel's browser (the new token goes to the keychain item
    /// "Deep Work · Google Calendar"/"oauth"); «Abriendo Google…» meanwhile, then a fresh read.
    func reconnectGoogle() {
        screen.reconnectOpen = false
        googleNotice = .opening; renderStatus()
        runtime.calendar.reconnect { [weak self] ok in
            guard let self else { return }
            googleNotice = ok ? nil : .reconnect
            render()
        }
    }
}

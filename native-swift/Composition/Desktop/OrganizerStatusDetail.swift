import AppKit
import MotionSystem

/// One origin in the sync detail: dot, name and how it is.
struct OrganizerStatusLine: Equatable {
    enum Tone: Equatable { case ok, syncing, pending, off, error }
    var name: String, note: String, tone: Tone
    var text: String { name.isEmpty ? note : name + ": " + note }
}

/// The sync detail under the bar's error notice («Notion: 1 error · Ver»): one 36 px row per origin and «Reintentar».
final class OrganizerStatusDetail: NSView {
    /// Room for its own margin while it draws its ground; none in the system's popover.
    var floats = true { didSet { needsLayout = true; needsDisplay = true } }
    var margin: CGFloat { floats ? 24 : 0 }
    var lines: [OrganizerStatusLine] = [] { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    /// Before it has a size the margins do not fit, and an inset that does not fit is `CGRect.null`: at infinity, and the button with it.
    var box: NSRect { let inner = bounds.insetBy(dx: margin, dy: margin); return inner.isNull ? bounds : inner }
    func height(width: CGFloat) -> CGFloat { 6 + CGFloat(lines.count) * 36 + 48 + 2 * margin }
    let retry = OrganizerButton("Reintentar", kind: .plain)
    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Detalle por origen")
        addSubview(retry)
    }
    override func layout() {
        super.layout()
        let size = retry.intrinsicContentSize
        retry.frame = NSRect(x: box.maxX - 14 - size.width, y: box.maxY - 8 - size.height, width: size.width, height: size.height)
    }
    override func accessibilityChildren() -> [Any]? { [retry] }
    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityValue() -> Any? { lines.map(\.text).joined(separator: ". ") }
    override func hitTest(_ point: NSPoint) -> NSView? {
        box.contains(convert(point, from: superview)) ? super.hitTest(point) : nil
    }
    override func draw(_ dirtyRect: NSRect) {
        let box = self.box, shape = NSBezierPath(continuousRect: box.insetBy(dx: 0.5, dy: 0.5), radius: 16)
        if floats { Theme.drawPopover(shape) }
        let font = OrganizerStyle.font(12)
        for (index, line) in lines.enumerated() {
            let row = NSRect(x: box.minX + 14, y: box.minY + 6 + CGFloat(index) * 36, width: box.width - 28, height: 36)
            if index < lines.count - 1 { OrganizerStyle.separator.setFill(); NSRect(x: row.minX, y: row.maxY - 1, width: row.width, height: 1).fill() }
            let dot = NSRect(x: row.minX, y: (row.midY - 4).rounded(), width: 8, height: 8)
            switch line.tone {
            case .syncing:
                OrganizerStyle.muted.setStroke()
                let ring = NSBezierPath(ovalIn: dot.insetBy(dx: 0.75, dy: 0.75)); ring.lineWidth = 1.5; ring.stroke()
            default:
                OrganizerStatusDetail.color(line.tone).setFill(); NSBezierPath(ovalIn: dot).fill()
            }
            let noteFont = line.tone == .pending || line.tone == .error ? OrganizerStyle.font(12, .semibold) : font
            let noteColor = line.tone == .error ? OrganizerStyle.error : line.tone == .pending ? OrganizerStyle.pendingText : OrganizerStyle.muted
            let noteWidth = min(ceil(OrganizerStyle.width(line.note, noteFont)), row.width * 0.55)
            let nameRect = NSRect(x: dot.maxX + 10, y: row.minY, width: row.width - 18 - noteWidth - 10, height: row.height)
            OrganizerStyle.draw(line.name.isEmpty ? line.note : line.name, in: nameRect, font: font, color: OrganizerStyle.ink, x: nameRect.minX)
            if !line.name.isEmpty {
                OrganizerStyle.draw(line.note, in: NSRect(x: row.maxX - noteWidth, y: row.minY, width: noteWidth, height: row.height),
                                    font: noteFont, color: noteColor)
            }
        }
    }
    static func color(_ tone: OrganizerStatusLine.Tone) -> NSColor {
        switch tone {
        case .ok: OrganizerStyle.ok
        case .syncing, .off: OrganizerStyle.off
        case .pending: OrganizerStyle.pending
        case .error: OrganizerStyle.error
        }
    }
}

/// The bar's notice slot (EstadosV2): one pill at a time, only when something needs an action.
enum OrganizerNotice: Equatable {
    /// The Google token expired or was revoked: «Reconectar Google».
    case reconnect
    /// The browser is open for the OAuth flow: «Abriendo Google…».
    case opening
    /// A sync error: «Notion: 1 error · Ver» opens the detail with «Reintentar».
    case error(String)
    /// Some calendar he chose is not there: «Faltan calendarios · Ver» opens the same detail, quiet.
    case missing
    /// Google Calendar is being read (launch): «Sincronizando calendario…», quiet and not clickable.
    case syncing
    var title: String {
        switch self {
        case .reconnect: "Reconectar Google"
        case .opening: "Abriendo Google…"
        case .syncing: "Sincronizando calendario…"
        case let .error(text): text + " · Ver"
        case .missing: "Faltan calendarios · Ver"
        }
    }
}

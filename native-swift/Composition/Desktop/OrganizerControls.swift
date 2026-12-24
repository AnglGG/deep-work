import AppKit
import MotionSystem

/// Colours and text drawing of the organizer's own chrome (the sync detail and Ajustes), from the theme tokens.
enum OrganizerStyle {
    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor { Theme.rgb(hex, alpha) }
    static let bar = Theme.toolbar
    static let line = Theme.line
    static let ink = Theme.text
    static let muted = Theme.text2
    static let white = Theme.surface
    static let control = Theme.control
    static let segments = Theme.track
    static let separator = Theme.grid
    /// Sync dots: al día, sin guardar, sin conexión / sin conectar, error.
    static let ok = Theme.ok
    static let pending = Theme.warnText
    static let off = Theme.muted
    static let error = Theme.error
    static let pendingText = Theme.warnText
    /// Window buttons, drawn only by offscreen renders (the real window draws its own).
    static let windowButtons = [rgb(0xFF5F57), rgb(0xFEBC2E), rgb(0x28C840)]

    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: size, weight: weight) }
    /// CSS «normal» line height of a font: ascender − descender + leading.
    static func lineHeight(_ font: NSFont) -> CGFloat { font.ascender - font.descender + font.leading }
    static func width(_ text: String, _ font: NSFont) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
    /// Draws one line of text centred vertically in `rect` the way CSS centres a line box.
    static func draw(_ text: String, in rect: NSRect, font: NSFont, color: NSColor, x: CGFloat? = nil) {
        let line = lineHeight(font)
        let top = rect.minY + (rect.height - line) / 2
        (text as NSString).draw(at: NSPoint(x: x ?? rect.minX, y: top + font.leading / 2), withAttributes: [.font: font, .foregroundColor: color])
    }
}

/// A button of the organizer's own chrome: the system's, with a closure.
final class OrganizerButton: SpokenButton {
    enum Kind: Equatable {
        /// «Reintentar», «Ahora no».
        case plain
        /// The one action of a panel, on ↵ («Reconectar»).
        case primary
        /// The window's notice («Reconectar Google», «Notion: 1 error · Ver»); `quiet`, in grey, when nothing failed.
        case notice
    }
    let kind: Kind
    var quiet = false { didSet { if quiet != oldValue { configure() } } }
    static let waiting = "arrow.triangle.2.circlepath"
    /// The drawing of a quiet notice: the arrows only while something is under way.
    var quietSymbol = OrganizerButton.waiting { didSet { if quietSymbol != oldValue { configure() } } }
    override var title: String { didSet { if title != oldValue { setAccessibilityLabel(title) } } }
    var handler: () -> Void
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }

    init(_ title: String, kind: Kind, handler: @escaping () -> Void = {}) {
        self.kind = kind; self.handler = handler
        super.init(frame: .zero)
        self.title = title; target = self; action = #selector(invoke)
        controlSize = .large; font = .systemFont(ofSize: NSFont.systemFontSize(for: .large)); setAccessibilityLabel(title); configure()
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func invoke() { handler() }
    private func configure() {
        bezelStyle = .push; borderShape = .capsule
        if kind == .primary { bezelColor = Theme.text; tintProminence = .primary; keyEquivalent = "\r" }
        guard kind == .notice else { return }
        if quiet { bezelStyle = .accessoryBarAction }
        showsBorderOnlyWhileMouseInside = quiet
        image = NSImage(systemSymbolName: quiet ? quietSymbol : "exclamationmark.triangle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [quiet ? .secondaryLabelColor : .systemYellow]))
        imagePosition = .imageLeading
    }
    var fittingWidth: CGFloat { ceil(intrinsicContentSize.width) }
}

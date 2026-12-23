import AppKit

/// Controls shared by the block card, the editor, the picker and the repeat dialog: the system's buttons, checkboxes and
/// radios, with the keys a task's row answers to while it has the focus. Only the colour discs are drawn here (the system
/// has a colour well, not a row of Google's eleven colours).
final class BlockButton: NSButton {
    enum Style {
        /// The one action of a panel (on ↵, or ⌘↵ in the editor, where ↵ belongs to the text), and any other.
        case primary, accent, bordered
        case icon(ThemeIcon), link, check(Bool), radio(Bool)
        /// On or off (a week day, «Todo el día»); with `chevron`, a menu.
        case day(Bool), chip(Bool), destination(NSColor, Bool), swatch(NSColor?, Bool)
    }
    var style: Style {
        didSet {
            configure()
            // A check that really flips tells VoiceOver its new value; the same value set again (a refresh) says nothing.
            if case let .check(on) = style, case let .check(was) = oldValue, on != was {
                valueChanges += 1
                NSAccessibility.post(element: self, notification: .valueChanged)
            }
        }
    }
    /// How many value changes this check has announced to VoiceOver (one per real flip).
    private(set) var valueChanges = 0
    var handler: () -> Void
    /// A coloured dot before the title; «⌄» after it, for a button that opens a menu.
    var dot: NSColor? { didSet { if dot != oldValue { configure() } } }
    var chevron = false { didSet { if chevron != oldValue { configure() } } }
    /// A leading symbol (the Meet camera) in its own colour.
    var leading: (icon: ThemeIcon, color: NSColor)? { didSet { configure() } }
    /// A control shown only on hover or focus (a row's «×») still takes the focus it is handed while hidden; ⇥ skips it
    /// while it is hidden (the key loop skips hidden views).
    var keepsFocusWhenHidden = false
    override var acceptsFirstResponder: Bool { isEnabled && (!isHidden || keepsFocusWhenHidden) }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
    /// The focus arrived or left (the block card outlines the focused row and shows its «×»).
    var onFocusChange: ((Bool) -> Void)?
    /// ⌫ (or ⌦) while this control has the focus: «Sacar del bloque» on a task row; nil leaves the key to others.
    var onDeleteKey: (() -> Void)?
    /// ⌘O or ⌘↩ while this control has the focus: «Abrir tarea» on a task row; nil leaves the keys to others.
    var onOpenKey: (() -> Void)?
    /// S while this control has the focus: «Cambiar a esta tarea» on a row of the running block; nil leaves the key.
    var onSwitchKey: (() -> Void)?
    /// `check` only: a press that starts on the title (right of the box, `titleX`) runs this instead of the check's
    /// action (the running block's row switches to its task there; the box still completes it). nil: the title does
    /// nothing when `boxOnly`, or the whole control is the check otherwise.
    var onTitlePress: (() -> Void)?
    /// `check` only: only the box (and Space, VoiceOver's press) runs the check's action; a press on the title runs
    /// `onTitlePress` or nothing. The block card's task rows: a second click on a title never completes a task.
    var boxOnly = false
    /// Where a check's title begins: the box and the gap after it.
    static let titleX: CGFloat = 20
    private var titlePress = false
    /// S with no modifier.
    static func isSwitchKey(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
            && event.charactersIgnoringModifiers?.lowercased() == "s"
    }
    /// ⌘O, ⌘↩ or ⌘ + Intro (no other modifier).
    static func isOpenKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else { return false }
        return event.keyCode == 36 || event.keyCode == 76 || event.charactersIgnoringModifiers?.lowercased() == "o"
    }
    override func keyDown(with event: NSEvent) {
        if let onDeleteKey, event.keyCode == 51 || event.keyCode == 117 { onDeleteKey(); return }
        if let onOpenKey, Self.isOpenKey(event) { onOpenKey(); return }
        if let onSwitchKey, Self.isSwitchKey(event) { onSwitchKey(); return }
        super.keyDown(with: event)
    }
    /// ⌘O and ⌘↩ arrive as key equivalents: the focused row takes them before any menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let onOpenKey, window?.firstResponder === self, Self.isOpenKey(event) { onOpenKey(); return true }
        return super.performKeyEquivalent(with: event)
    }
    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onFocusChange?(false) }
        return resigned
    }
    /// A check is a checkbox for VoiceOver, its value on (1) or off (0); its label is the task and its help the effect.
    override func accessibilityRole() -> NSAccessibility.Role? {
        if case .check = style { return .checkBox }
        return super.accessibilityRole()
    }
    override func accessibilityValue() -> Any? {
        if case let .check(on) = style { return NSNumber(value: on ? 1 : 0) }
        return super.accessibilityValue()
    }

    init(_ title: String, style: Style, label: String? = nil, action: @escaping () -> Void = {}) {
        self.style = style; handler = action
        super.init(frame: .zero)
        self.title = title; target = self; self.action = #selector(invoke)
        setAccessibilityLabel(label ?? title); if case .icon = style { toolTip = label }
        configure()
    }
    required init?(coder: NSCoder) { fatalError() }
    /// The system's button for each style.
    private func configure() {
        func push(_ size: NSControl.ControlSize = .large) {
            bezelStyle = .push; isBordered = true; controlSize = size; font = .systemFont(ofSize: NSFont.systemFontSize(for: size))
        }
        func toggle(_ on: Bool) { setButtonType(.pushOnPushOff); push(); state = on ? .on : .off }
        switch style {
        case .primary, .accent:
            setButtonType(.momentaryPushIn); push(); keyEquivalent = "\r"
            if case .accent = style { keyEquivalentModifierMask = .command }
        case .bordered: setButtonType(.momentaryPushIn); push()
        case let .icon(icon):
            setButtonType(.momentaryPushIn); push(.regular); bezelStyle = .accessoryBarAction; showsBorderOnlyWhileMouseInside = true; borderShape = .circle
            image = icon.image(size: 14, weight: .medium); imagePosition = .imageOnly; contentTintColor = .secondaryLabelColor
        case .link:
            setButtonType(.momentaryPushIn); push(.small); bezelStyle = .accessoryBarAction; showsBorderOnlyWhileMouseInside = true; contentTintColor = .secondaryLabelColor
        case let .check(on): setButtonType(.switch); controlSize = .regular; font = .systemFont(ofSize: NSFont.systemFontSize); state = on ? .on : .off
        case let .radio(on): setButtonType(.radio); controlSize = .regular; font = .systemFont(ofSize: NSFont.systemFontSize); state = on ? .on : .off
        case let .day(on): toggle(on); borderShape = .circle
        case let .chip(on): if chevron { setButtonType(.momentaryPushIn); push() } else { toggle(on) }
        case let .destination(color, on): toggle(on); image = Self.disc(color); imagePosition = .imageLeading
        case .swatch: isBordered = false; imagePosition = .noImage
        }
        if let leading { image = leading.icon.image(size: 13).withSymbolConfiguration(.init(paletteColors: [leading.color])); imagePosition = .imageLeading }
        if let dot, case .chip = style { image = Self.disc(dot); imagePosition = .imageLeading }
        if chevron, image == nil { image = ThemeIcon.chevronDown.image(size: 10, weight: .semibold); imagePosition = .imageTrailing }
        // A menu opens on the press, as the system's.
        sendAction(on: chevron ? .leftMouseDown : .leftMouseUp)
        tint(); needsDisplay = true
    }
    /// Off, it is grey as any other: AppKit dims the words over a full tint until they cannot be read.
    override var isEnabled: Bool { didSet { tint() } }
    private func tint() {
        switch style { case .primary, .accent: tintProminence = isEnabled ? .primary : .none; default: tintProminence = isEnabled ? .automatic : .none }
    }
    private static func disc(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 10, height: 10), flipped: false) { color.setFill(); NSBezierPath(ovalIn: $0.insetBy(dx: 1, dy: 1)).fill(); return true }
    }
    @objc func invoke() { if titlePress { onTitlePress?() } else { handler() } }
    /// Whether a press at `point` (in this control) is the title's, not the box's.
    func pressesTitle(at point: NSPoint) -> Bool { (boxOnly || onTitlePress != nil) && point.x >= Self.titleX }
    /// A press on the title part (`onTitlePress`): the same as releasing the pointer there.
    func pressTitle() { titlePress = true; invoke(); titlePress = false }
    override func mouseDown(with event: NSEvent) {
        titlePress = pressesTitle(at: convert(event.locationInWindow, from: nil))
        defer { titlePress = false }
        // The box shows the press only when the press is the box's.
        if titlePress { invoke() } else { super.mouseDown(with: event) }
    }
    /// Reached with the keyboard (⇥) inside a scrolled list (the block card's rows): scrolled into view with a little room.
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became, enclosingScrollView != nil { scrollToVisible(bounds.insetBy(dx: 0, dy: -8)) }
        if became { onFocusChange?(true) }
        return became
    }

    /// Width for the title with the system's margins.
    var fittingWidth: CGFloat { if case .swatch = style { return 20 }; return ceil(intrinsicContentSize.width) }
    override func draw(_ dirtyRect: NSRect) {
        guard case let .swatch(fill, on) = style else { super.draw(dirtyRect); return }
        let disc = NSRect(x: (bounds.width - 20) / 2, y: (bounds.height - 20) / 2, width: 20, height: 20)
        if let fill {
            if on { let ring = NSBezierPath(ovalIn: disc.insetBy(dx: -3, dy: -3)); ring.lineWidth = 2; fill.setStroke(); ring.stroke() }
            fill.setFill(); NSBezierPath(ovalIn: disc).fill()
            if on { ThemeIcon.check.draw(in: disc.insetBy(dx: 5, dy: 5), color: Theme.white, weight: .bold) }
        } else {
            // The calendar's own colour: dashed ring around its dot.
            let ring = NSBezierPath(ovalIn: disc.insetBy(dx: 0.75, dy: 0.75)); ring.lineWidth = 1.2; ring.setLineDash([2, 1.6], count: 2, phase: 0)
            (on ? Theme.text : Theme.lineStrong).setStroke(); ring.stroke()
            (dot ?? Theme.accent).setFill(); NSBezierPath(ovalIn: disc.insetBy(dx: 6, dy: 6)).fill()
        }
    }
}

/// Text helpers for the block views (wrapping at a given width).
enum BlockText {
    static func lines(_ text: String, width: CGFloat, font: NSFont) -> [String] {
        text.components(separatedBy: "\n").flatMap { PlannerText.wrap($0, width: width, font: font, breaksLongWords: true) }
    }
    static func draw(_ text: String, at point: NSPoint, font: NSFont, color: NSColor) {
        PlannerText.draw(text, x: point.x, top: point.y, height: ceil(font.ascender - font.descender), font: font, color: color)
    }
    /// Initials on a coloured disc (22 pt), as the guests rows draw them.
    static func avatar(_ initials: String, center: NSPoint, color: NSColor) {
        color.setFill(); NSBezierPath(ovalIn: NSRect(x: center.x - 11, y: center.y - 11, width: 22, height: 22)).fill()
        let font = NSFont.systemFont(ofSize: 10, weight: .semibold), width = PlannerText.width(initials, font)
        PlannerText.draw(initials, x: center.x - width / 2, top: center.y - 7, height: 14, font: font, color: Theme.white)
    }
    static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "@" }).prefix(2)
        return words.map { String($0.prefix(1)).uppercased() }.joined()
    }
}

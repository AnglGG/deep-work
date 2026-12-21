import AppKit

/// Controls shared by the block card, the editor and the repeat dialog (BloquePopover, BloqueEditor, BloqueGestos):
/// `dw-btn-primary`, `dw-btn`, `dw-icon-btn`, `ed-field` and quiet text links, drawn with the theme tokens.
final class BlockButton: NSButton {
    enum Style { case primary, bordered, icon(ThemeIcon), field, link
        /// «Todo el día», the Termina radios, the L–D week days and the colour discs of BloqueEditor.
        case check(Bool), radio(Bool), day(Bool), swatch(NSColor?, Bool)
        /// Editores relajados: a pill in the field fill (ink when `on`, like «Deep work»); a destination pill filled with
        /// its colour when chosen; the accent capsule «Guardar en … ⌘↵».
        case chip(Bool), destination(NSColor, Bool), accent
    }
    var style: Style {
        didSet {
            needsDisplay = true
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
    var font13 = NSFont.systemFont(ofSize: 13, weight: .regular)
    /// `field` only: a coloured dot before the text and «▾» after it.
    var dot: NSColor?, chevron = false
    /// `field` only: the focus ring of the menu that is open (BloqueEditor «Repetición»).
    var focused = false { didSet { needsDisplay = true } }
    var trailing: String?
    /// A leading icon (the Meet camera) in its own colour.
    var leading: (icon: ThemeIcon, color: NSColor)?
    private(set) var feedback: ControlFeedback!
    /// A control shown only on hover or focus (a row's «×») still takes the focus it is handed while hidden; ⇥ skips it
    /// while it is hidden (the key loop skips hidden views).
    var keepsFocusWhenHidden = false
    /// `check` only: the box's top in the button; nil centres it (a two-line row keeps it beside its first line).
    var boxTop: CGFloat? { didSet { needsDisplay = true } }
    override var acceptsFirstResponder: Bool { isEnabled && (!isHidden || keepsFocusWhenHidden) }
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
    /// Where a check's title begins: the 15 pt box and the gap after it.
    static let titleX: CGFloat = 18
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
        self.title = title; isBordered = false; focusRingType = .none; target = self; self.action = #selector(invoke)
        setAccessibilityLabel(label ?? title); if case .icon = style { toolTip = label }
        setButtonType(.momentaryChange)
        feedback = ControlFeedback(self)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { if titlePress { onTitlePress?() } else { handler() } }
    /// Whether a press at `point` (in this control) is the title's, not the box's.
    func pressesTitle(at point: NSPoint) -> Bool { (boxOnly || onTitlePress != nil) && point.x >= Self.titleX }
    /// A press on the title part (`onTitlePress`): the same as releasing the pointer there.
    func pressTitle() { titlePress = true; invoke(); titlePress = false }
    override func mouseDown(with event: NSEvent) {
        titlePress = pressesTitle(at: convert(event.locationInWindow, from: nil))
        defer { titlePress = false }
        // The box shows the press only when the press is the box's.
        let box = !titlePress
        if box { feedback.press(true) }; super.mouseDown(with: event); if box { feedback.press(false) }
    }
    /// Reached with the keyboard (⇥) inside a scrolled list (the block card's rows): scrolled into view with a little room.
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became, enclosingScrollView != nil { scrollToVisible(bounds.insetBy(dx: 0, dy: -8)) }
        if became { onFocusChange?(true) }
        return became
    }

    var textFont: NSFont {
        switch style {
        case .primary, .accent: NSFont.systemFont(ofSize: 13, weight: .semibold)
        case .link: NSFont.systemFont(ofSize: 12)
        case .chip, .destination: NSFont.systemFont(ofSize: 12.5, weight: .medium)
        default: font13
        }
    }
    /// Width for the title with the style's padding.
    var fittingWidth: CGFloat {
        let text = PlannerText.width(title, textFont) + (trailing.map { PlannerText.width(" " + $0, textFont) } ?? 0)
        switch style {
        case .icon: return 28
        case .check, .radio: return ceil(text) + 22
        case .day: return 26
        case .swatch: return 20
        case .primary: return ceil(text) + 28
        case .bordered: return ceil(text) + 24 + (leading == nil ? 0 : 24)
        case .field: return ceil(text) + 18 + (dot == nil ? 0 : 14) + (chevron ? 14 : 0)
        case .link: return ceil(text)
        case .chip: return ceil(text) + 22 + (dot == nil ? 0 : 14) + (chevron ? 14 : 0) + (leading == nil ? 0 : 20)
        case .destination: return ceil(text) + 22 + 14
        case .accent: return ceil(text) + 32
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        var color = Theme.text
        switch style {
        case .primary:
            let path = NSBezierPath(continuousRect: bounds, radius: 8)
            Theme.primary.setFill(); path.fill(); feedback.fill(path, .primary); color = Theme.onPrimary
        case .bordered:
            let path = NSBezierPath(continuousRect: rect, radius: 7.5)
            Theme.control.setFill(); path.fill(); feedback.fill(path); Theme.cardBorder(Theme.control).setStroke(); path.stroke()
        case .field:
            let path = NSBezierPath(continuousRect: rect, radius: 7.5)
            if focused {
                Theme.accent.withAlphaComponent(0.25).setStroke()
                let ring = NSBezierPath(continuousRect: bounds.insetBy(dx: -1.5, dy: -1.5), radius: 9.5); ring.lineWidth = 3; ring.stroke()
            }
            Theme.control.setFill(); path.fill(); feedback.fill(path); (focused ? Theme.accent : feedback.blend(Theme.cardBorder(Theme.control), Theme.muted)).setStroke(); path.stroke()
        case let .icon(icon):
            feedback.fill(NSBezierPath(continuousRect: bounds, radius: 8))
            icon.draw(in: NSRect(x: (bounds.width - 16) / 2, y: (bounds.height - 16) / 2, width: 16, height: 16), color: feedback.blend(Theme.text2, Theme.text))
            return
        case .link: color = feedback.blend(Theme.text2, Theme.text)
        case let .chip(on):
            let path = NSBezierPath(continuousRect: bounds, radius: bounds.height / 2)
            (on ? EditorTokens.ink : EditorTokens.field).setFill(); path.fill(); feedback.fill(path, on ? .primary : .surface)
            color = on ? EditorTokens.card : (isEnabled ? EditorTokens.ink : EditorTokens.muted)
            if focused || window?.firstResponder === self { EditorTokens.drawFocus(NSBezierPath(continuousRect: bounds.insetBy(dx: -2, dy: -2), radius: bounds.height / 2 + 2)) }
        case let .destination(fill, on):
            let path = NSBezierPath(continuousRect: bounds, radius: bounds.height / 2)
            (on ? fill : EditorTokens.field).setFill(); path.fill(); feedback.fill(path, on ? .primary : .surface)
            color = on ? EditorDestination.onColor : EditorTokens.muted
            (on ? EditorDestination.onColor : fill).setFill()
            NSBezierPath(ovalIn: NSRect(x: 10, y: bounds.midY - 4, width: 8, height: 8)).fill()
            if window?.firstResponder === self { EditorTokens.drawFocus(NSBezierPath(continuousRect: bounds.insetBy(dx: -2, dy: -2), radius: bounds.height / 2 + 2)) }
            let font = textFont, height = ceil(font.ascender - font.descender)
            PlannerText.draw(title, x: 24, top: (bounds.height - height) / 2, height: height, font: font, color: color); return
        case .accent:
            let path = NSBezierPath(continuousRect: bounds, radius: bounds.height / 2)
            (isEnabled ? EditorTokens.accent : EditorTokens.field).setFill(); path.fill(); feedback.fill(path, .primary)
            color = isEnabled ? EditorTokens.onAccent : EditorTokens.muted
            if window?.firstResponder === self { EditorTokens.drawFocus(NSBezierPath(continuousRect: bounds.insetBy(dx: -2, dy: -2), radius: bounds.height / 2 + 2)) }
        case let .check(on):
            let box = NSRect(x: 0.5, y: (boxTop ?? (bounds.height - 15) / 2) + 0.5, width: 14, height: 14)
            let path = NSBezierPath(continuousRect: box, radius: 3.5)
            if on { Theme.primary.setFill(); path.fill(); feedback.fill(path, .primary); ThemeIcon.check.draw(in: box.insetBy(dx: 2, dy: 2), color: Theme.onPrimary) }
            else { Theme.control.setFill(); path.fill(); feedback.fill(path); feedback.blend(Theme.controlOutline, Theme.muted).setStroke(); path.stroke() }
            let font = font13, height = ceil(font.ascender - font.descender)
            PlannerText.draw(title, x: 22, top: (bounds.height - height) / 2, height: height, font: font, color: Theme.text); return
        case let .radio(on):
            let ring = NSBezierPath(ovalIn: NSRect(x: 0.75, y: (bounds.height - 15) / 2 + 0.75, width: 13.5, height: 13.5)); ring.lineWidth = 1.5
            Theme.control.setFill(); ring.fill(); feedback.fill(ring)
            (on ? Theme.primary : feedback.blend(Theme.lineStrong, Theme.muted)).setStroke(); ring.stroke()
            if on { Theme.primary.setFill(); NSBezierPath(ovalIn: NSRect(x: 4, y: (bounds.height - 15) / 2 + 4, width: 7, height: 7)).fill() }
            let font = font13, height = ceil(font.ascender - font.descender)
            PlannerText.draw(title, x: 22, top: (bounds.height - height) / 2, height: height, font: font, color: Theme.text); return
        case let .day(on):
            (on ? Theme.primary : Theme.sunken).setFill(); NSBezierPath(ovalIn: bounds).fill(); feedback.fill(NSBezierPath(ovalIn: bounds), on ? .primary : .surface)
            let font = NSFont.systemFont(ofSize: 12, weight: .semibold), width = PlannerText.width(title, font)
            PlannerText.draw(title, x: (bounds.width - width) / 2, top: (bounds.height - 15) / 2, height: 15, font: font, color: on ? Theme.onPrimary : Theme.text2); return
        case let .swatch(fill, on):
            let disc = NSRect(x: (bounds.width - 20) / 2, y: (bounds.height - 20) / 2, width: 20, height: 20)
            if let fill {
                if on { let ring = NSBezierPath(ovalIn: disc.insetBy(dx: -3, dy: -3)); ring.lineWidth = 2; fill.setStroke(); ring.stroke() }
                fill.setFill(); NSBezierPath(ovalIn: disc).fill(); feedback.fill(NSBezierPath(ovalIn: disc), .primary)
                if on { ThemeIcon.check.draw(in: disc.insetBy(dx: 5, dy: 5), color: Theme.white) }
            } else {
                // The calendar's own colour: dashed ring around its dot.
                let ring = NSBezierPath(ovalIn: disc.insetBy(dx: 0.75, dy: 0.75)); ring.lineWidth = 1.2; ring.setLineDash([2, 1.6], count: 2, phase: 0)
                feedback.fill(NSBezierPath(ovalIn: disc))
                (on ? Theme.text : Theme.lineStrong).setStroke(); ring.stroke()
                (dot ?? Theme.accent).setFill(); NSBezierPath(ovalIn: disc.insetBy(dx: 6, dy: 6)).fill()
            }
            return
        }
        let font = textFont, height = ceil(font.ascender - font.descender)
        var x: CGFloat
        switch style {
        case .field: x = 9
        case .chip: x = 11
        case .link: x = 0
        default: x = (bounds.width - PlannerText.width(title, font) - (trailing.map { PlannerText.width(" " + $0, font) } ?? 0) - (leading == nil ? 0 : 24)) / 2
        }
        let top = (bounds.height - height) / 2
        if let leading {
            leading.icon.draw(in: NSRect(x: x, y: (bounds.height - 18) / 2, width: 18, height: 18), color: leading.color); x += 24
        }
        if let dot {
            dot.setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: bounds.midY - 4, width: 8, height: 8)).fill(); x += 14
        }
        PlannerText.draw(title, x: x, top: top, height: height, font: font, color: color)
        x += PlannerText.width(title, font)
        if let trailing { PlannerText.draw(" " + trailing, x: x, top: top, height: height, font: font, color: color.withAlphaComponent(0.6)) }
        if chevron {
            if case .chip = style { ThemeIcon.chevronDown.draw(in: NSRect(x: bounds.width - 21, y: bounds.midY - 5, width: 10, height: 10), color: EditorTokens.muted, stroke: 2.4) }
            else { PlannerText.draw("▾", x: bounds.width - 9 - 8, top: top + 1, height: height, font: NSFont.systemFont(ofSize: 9), color: Theme.text2) }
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

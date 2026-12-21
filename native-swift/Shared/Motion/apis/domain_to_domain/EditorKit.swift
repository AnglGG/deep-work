import AppKit

/// «Editores relajados» (DESIGN.md, 21/12/2026): the tokens shared by the task editor, the block editor and the quick
/// capture, so the three read as one piece. Dynamic colours (light/dark, and «Aumentar contraste» where text is involved).
public enum EditorTokens {
    public static let cardRadius: CGFloat = 28, cardPadding: CGFloat = 20, fieldRadius: CGFloat = 14
    /// Between fields, between chips, before the footer.
    public static let gap: CGFloat = 12, chipGap: CGFloat = 6, footerGap: CGFloat = 18
    public static let chipHeight: CGFloat = 30, buttonHeight: CGFloat = 30

    public static let canvas = Theme.color(0xF3EFE7, 0x141414)
    public static let card = Theme.color(0xFFFFFF, 0x1C1C1C)
    public static let ink = Theme.color(0x1B1B1A, 0xF1EFEA)
    /// Secondary text: ≥ 4.5:1 on `card` and on `field` over `card` in both themes.
    public static let muted = Theme.color(0x6E6A63, 0xA39F98, high: 0x4A4640, highDark: 0xCFCBC4)
    /// Placeholders: ≥ 4.5:1 on `field` (the prototype's first pass failed at 3.29:1 with #8C877F).
    public static let faint = Theme.color(0x6F6A63, 0xA9A59E, high: 0x4A4640, highDark: 0xCFCBC4)
    /// The fill of a field or a resting chip: no border.
    public static let field = Theme.color(0x1B1B1A, 0xFFFFFF, alpha: 0.045, darkAlpha: 0.055, highAlpha: 0.10, highDarkAlpha: 0.14)
    /// Only in dark (and with more contrast): the card's 1 px edge.
    public static let hairline = Theme.color(0x000000, 0xFFFFFF, alpha: 0, darkAlpha: 0.08, highAlpha: 0.35, highDarkAlpha: 0.45)
    public static let accent = Theme.color(0x2F6FEB, 0x5B8EF5, high: 0x1F56C4, highDark: 0x8DB2FF)
    public static let onAccent = Theme.color(0xFFFFFF, 0x141414)
    /// The only visible outline: around the focused field or control.
    public static let focusRing = Theme.color(0x2F6FEB, 0x5B8EF5, alpha: 0.55, darkAlpha: 0.6, highAlpha: 1, highDarkAlpha: 1)
    public static let shadow = Theme.color(0x281E0A, 0x000000, alpha: 0.14, darkAlpha: 0.55)
    // Status pills: the only colour besides the accent and the destination.
    public static let draftFill = Theme.color(0xFBF0CF, 0x3A2F10), draftText = Theme.color(0x7A5A00, 0xF2CF6B)
    public static let okFill = Theme.color(0xE3F3E6, 0x183322), okText = Theme.color(0x1F7A3A, 0x7BD58F)

    /// The editor card grows from 0.96 with this spring when it opens («suave», chosen by Ángel on 21/12/2026: about
    /// 4 % past the scale, the only spring above the 1 % rule of «Movimiento premium»).
    public static let entry = MotionSpring(response: 0.44, damping: 0.72)
    public static let entryScale: CGFloat = 0.96
    /// Content swaps (destination, secondary fields): blur 6, rise 4, no overshoot.
    public static let swap = MotionSpring(response: 0.38, damping: 0.9)
    public static let swapBlur: CGFloat = 6

    /// Todoist's priority flags: 1 red, 2 orange, 3 blue, 4 (none) an outline in `faint`.
    public static func priorityColor(_ priority: Int) -> NSColor {
        switch priority {
        case 1: Theme.color(0xD1453B, 0xFF7066)
        case 2: Theme.color(0xEB8909, 0xFF9A14)
        case 3: Theme.color(0x246FE0, 0x5297FF)
        default: faint
        }
    }

    /// Fills the editor card: continuous corners, a soft low shadow and, in dark, a 1 px edge.
    public static func drawCard(_ rect: NSRect) {
        let path = NSBezierPath(continuousRect: rect, radius: cardRadius)
        NSGraphicsContext.saveGraphicsState()
        let shade = NSShadow(); shade.shadowColor = shadow
        shade.shadowOffset = NSSize(width: 0, height: -18); shade.shadowBlurRadius = 48; shade.set()
        card.setFill(); path.fill()
        NSGraphicsContext.restoreGraphicsState()
        let edge = NSBezierPath(continuousRect: rect.insetBy(dx: 0.5, dy: 0.5), radius: cardRadius - 0.5)
        edge.lineWidth = 1; hairline.setStroke(); edge.stroke()
    }
    /// A field's fill, and the focus ring when `focused`.
    public static func drawField(_ rect: NSRect, focused: Bool, radius: CGFloat = fieldRadius) {
        let path = NSBezierPath(continuousRect: rect, radius: radius)
        (focused ? card : field).setFill(); path.fill()
        if focused { drawFocus(path) }
    }
    public static func drawFocus(_ path: NSBezierPath) {
        path.lineWidth = 2; focusRing.setStroke(); path.stroke()
    }
    /// Todoist-style flag, `filled` for priorities 1–3.
    public static func drawFlag(in rect: NSRect, color: NSColor, filled: Bool) {
        let s = min(rect.width, rect.height) / 14, x = rect.minX, y = rect.minY
        let flag = NSBezierPath()
        flag.move(to: NSPoint(x: x + 2 * s, y: y + 13 * s)); flag.line(to: NSPoint(x: x + 2 * s, y: y + 1.5 * s))
        flag.line(to: NSPoint(x: x + 10.5 * s, y: y + 1.5 * s)); flag.line(to: NSPoint(x: x + 8.6 * s, y: y + 4.8 * s))
        flag.line(to: NSPoint(x: x + 10.5 * s, y: y + 8.1 * s)); flag.line(to: NSPoint(x: x + 2 * s, y: y + 8.1 * s))
        flag.lineWidth = 1.5; flag.lineJoinStyle = .round
        if filled { color.setFill(); flag.fill() }
        color.setStroke(); flag.stroke()
    }
}

/// Where an item created or edited in Deep Work is saved (DESIGN.md › Editores relajados; destinos.md). Tasks offer
/// Deep Work, Todoist and Notion; blocks add Google Calendar (Ángel, 21/12/2026: Google is not a task destination).
public enum EditorDestination: String, CaseIterable, Hashable {
    case deepWork, todoist, notion, google
    public static let forTasks: [EditorDestination] = [.deepWork, .todoist, .notion]
    public static let forBlocks: [EditorDestination] = [.deepWork, .todoist, .notion, .google]

    public var name: String {
        switch self { case .deepWork: "Deep Work"; case .todoist: "Todoist"; case .notion: "Notion"; case .google: "Google" }
    }
    /// The pill's fill when chosen (and its dot when not).
    public var color: NSColor {
        switch self {
        case .deepWork: Theme.color(0x3A3A38, 0xD9D6CF)
        case .todoist: Theme.color(0xC8382A, 0xF07A6C)
        case .notion: Theme.color(0x3B3B3B, 0xD0D0D0)
        case .google: Theme.color(0x1F63D1, 0x79A5FF)
        }
    }
    /// Text on the chosen pill: white in light, carbon in dark (≥ 4.5:1 on each fill).
    public static let onColor = Theme.color(0xFFFFFF, 0x141414)

    public enum Field: String, CaseIterable, Hashable {
        case title, priority, project, start, end, allDay, deep, calendar, color, reminder, task, notes, location, repetition, guests, meet
        public var label: String {
            switch self {
            case .title: "título"; case .priority: "prioridad"; case .project: "proyecto"; case .start: "hora"; case .end: "fin"
            case .allDay: "todo el día"; case .deep: "Deep work"; case .calendar: "calendario"; case .color: "color"
            case .reminder: "aviso"; case .task: "tarea enlazada"; case .notes: "descripción"; case .location: "ubicación"
            case .repetition: "repetición"; case .guests: "invitados"; case .meet: "Google Meet"
            }
        }
    }
    public enum Support: Equatable { case native, lossy(String), none }

    /// What each destination keeps of a field, from its real API (destinos.md). Lossy fields stay with a note;
    /// fields with `.none` and a value make the editor warn «se perderá», never silently.
    public func support(_ field: Field) -> Support {
        switch (self, field) {
        case (_, .title): return .native
        case (.deepWork, _): return field == .guests || field == .meet ? .none : .native
        case (.todoist, .priority), (.todoist, .project), (.todoist, .start), (.todoist, .notes), (.todoist, .allDay): return .native
        case (.todoist, .end): return .lossy("En Todoist el fin se guarda como duración")
        case (.todoist, .repetition): return .lossy("Todoist guarda la repetición como texto («cada lunes»)")
        case (.todoist, .deep), (.todoist, .task): return .lossy("Se guarda solo en Deep Work")
        case (.notion, .priority), (.notion, .project), (.notion, .notes), (.notion, .allDay): return .native
        case (.notion, .start), (.notion, .end): return .lossy("En Notion el horario se guarda en «Fecha límite»")
        case (.notion, .deep), (.notion, .task): return .lossy("Se guarda solo en Deep Work")
        case (.google, .priority), (.google, .project): return .none
        case (.google, _): return .native
        default: return .none
        }
    }
    /// Fields that hold a value and this destination cannot keep: what the loss notice names.
    public func lost(_ filled: Set<Field>) -> [Field] {
        Field.allCases.filter { filled.contains($0) && support($0) == .none }
    }
    /// «Notion no guarda ubicación y Google Meet. Se perderá al guardar aquí.»; nil when nothing is lost.
    public func lossNotice(_ filled: Set<Field>) -> String? {
        let names = lost(filled).map(\.label)
        guard !names.isEmpty else { return nil }
        let list = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " y " + names.last!
        return "\(name) no guarda \(list). Se perderá al guardar aquí."
    }
}

/// A pill with an optional leading mark (a project logo, a priority flag, a colour dot), its title and a chevron.
/// A click, ↵ or space opens its menu; rows can carry a grey detail on the right (the destination of a project) and
/// a ⌘ shortcut. Shared by the editors and the quick capture.
public final class EditorChip: NSView {
    public enum Mark: Equatable {
        case none
        /// A rounded square with a letter (the project's logo stand-in) or a template image tinted white.
        case logo(NSColor, String)
        case image(NSImage)
        /// A full-colour picture (a project's real logo), drawn untinted in a rounded square.
        case picture(NSImage)
        case flag(priority: Int)
        case dot(NSColor)
    }
    public struct Item {
        public var title: String, detail: String?, key: String?, on: Bool, mark: Mark, action: () -> Void
        public init(_ title: String, detail: String? = nil, key: String? = nil, on: Bool = false, mark: Mark = .none, action: @escaping () -> Void) {
            self.title = title; self.detail = detail; self.key = key; self.on = on; self.mark = mark; self.action = action
        }
    }
    public var title: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true; setAccessibilityValue(title) } }
    public var mark: Mark { didSet { needsDisplay = true } }
    /// Drawn in ink (the chosen state of a toggle like «Deep work»).
    public var selected = false { didSet { needsDisplay = true; setAccessibilitySelected(selected) } }
    /// nil: a toggle (the action runs on click, no chevron).
    public var items: (() -> [Item])?
    public var onToggle: (() -> Void)?
    /// Focus left the chip (an editor saves when focus leaves all of its controls).
    public var onBlur: (() -> Void)?
    public var isEnabled = true { didSet { needsDisplay = true; setAccessibilityEnabled(isEnabled) } }
    private lazy var feedback = ControlFeedback(self, scales: true)
    static let font = NSFont.systemFont(ofSize: 12.5, weight: .medium)

    public init(_ title: String, mark: Mark = .none, label: String) {
        self.title = title; self.mark = mark
        super.init(frame: NSRect(x: 0, y: 0, width: 80, height: EditorTokens.chipHeight))
        setAccessibilityElement(true); setAccessibilityRole(.popUpButton); setAccessibilityLabel(label); setAccessibilityValue(title)
        _ = feedback
    }
    required init?(coder: NSCoder) { fatalError() }
    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { isEnabled }
    public override var canBecomeKeyView: Bool { isEnabled }
    public override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    public override func resignFirstResponder() -> Bool { needsDisplay = true; onBlur?(); return true }
    public override func drawFocusRingMask() {}
    public override var focusRingMaskBounds: NSRect { .zero }

    var markWidth: CGFloat { mark == .none ? 0 : (mark.isLogo ? 20 : 13) + 6 }
    public override var intrinsicContentSize: NSSize {
        let text = (title as NSString).size(withAttributes: [.font: Self.font]).width
        let chevron: CGFloat = items == nil ? 0 : 14
        let lead: CGFloat = mark.isLogo ? 5 : 11
        return NSSize(width: ceil(lead + markWidth + text + chevron + 11), height: EditorTokens.chipHeight)
    }

    public override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(continuousRect: bounds, radius: bounds.height / 2)
        (selected ? EditorTokens.ink : EditorTokens.field).setFill(); path.fill()
        feedback.fill(path, selected ? .primary : .surface)
        let textColor = selected ? EditorTokens.card : (isEnabled ? EditorTokens.ink : EditorTokens.muted)
        var x: CGFloat = mark.isLogo ? 5 : 11
        let mid = bounds.midY
        switch mark {
        case .none: break
        case let .logo(color, letter):
            let box = NSRect(x: x, y: mid - 10, width: 20, height: 20)
            color.setFill(); NSBezierPath(continuousRect: box, radius: 6).fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5, weight: .bold), .foregroundColor: NSColor.white]
            let size = (letter as NSString).size(withAttributes: attrs)
            (letter as NSString).draw(at: NSPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2), withAttributes: attrs)
            x += 26
        case let .image(image):
            ThemeIcon.tint(image, in: NSRect(x: x, y: mid - 7, width: 14, height: 14), color: textColor)
            x += 19
        case let .picture(image):
            let box = NSRect(x: x, y: mid - 10, width: 20, height: 20)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(continuousRect: box, radius: 6).addClip()
            image.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
            x += 26
        case let .flag(priority):
            EditorTokens.drawFlag(in: NSRect(x: x, y: mid - 7, width: 13, height: 14), color: EditorTokens.priorityColor(priority), filled: priority < 4)
            x += 19
        case let .dot(color):
            color.setFill(); NSBezierPath(ovalIn: NSRect(x: x + 2, y: mid - 4, width: 8, height: 8)).fill()
            x += 16
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: textColor]
        let size = (title as NSString).size(withAttributes: attrs)
        let room = bounds.width - x - (items == nil ? 11 : 25)
        (title as NSString).draw(with: NSRect(x: x, y: mid - size.height / 2, width: max(0, room), height: size.height),
                                 options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
        if items != nil {
            ThemeIcon.chevronDown.draw(in: NSRect(x: bounds.width - 21, y: mid - 5, width: 10, height: 10), color: EditorTokens.muted, stroke: 2.4)
        }
        if window?.firstResponder === self { EditorTokens.drawFocus(NSBezierPath(continuousRect: bounds.insetBy(dx: -2, dy: -2), radius: bounds.height / 2 + 2)) }
    }

    public override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        feedback.press(true)
        window?.makeFirstResponder(self)
        feedback.press(false)
        activate()
    }
    public override func keyDown(with event: NSEvent) {
        guard isEnabled, [36, 76, 49, 125].contains(event.keyCode) else { super.keyDown(with: event); return }
        activate()
    }
    public override func accessibilityPerformPress() -> Bool { activate(); return true }
    public override func accessibilityPerformShowMenu() -> Bool { activate(); return true }

    /// The menu (or the toggle), as a click would.
    public func activate() {
        guard isEnabled else { return }
        guard let items else { onToggle?(); return }
        let menu = Self.menu(items())
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 4), in: self)
    }

    /// The rows of a chip's menu: title, grey detail at the right and a ⌘ shortcut. Exposed for tests.
    public static func menu(_ items: [Item]) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        let width = items.map { ($0.title as NSString).size(withAttributes: [.font: NSFont.menuFont(ofSize: 13)]).width }.max() ?? 0
        for item in items {
            let row = EditorMenuItem(item)
            if let detail = item.detail {
                let text = NSMutableAttributedString(string: item.title, attributes: [.font: NSFont.menuFont(ofSize: 13)])
                let style = NSMutableParagraphStyle(); style.tabStops = [NSTextTab(textAlignment: .left, location: width + 28)]
                text.append(NSAttributedString(string: "\t" + detail, attributes: [.font: NSFont.menuFont(ofSize: 11.5), .foregroundColor: NSColor.secondaryLabelColor]))
                text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
                row.attributedTitle = text
            }
            menu.addItem(row)
        }
        return menu
    }
}

extension EditorChip.Mark {
    var isLogo: Bool {
        switch self { case .logo, .picture: return true; default: return false }
    }
}

/// One menu row that runs its closure.
final class EditorMenuItem: NSMenuItem {
    let run: () -> Void
    init(_ item: EditorChip.Item) {
        run = item.action
        super.init(title: item.title, action: #selector(fire), keyEquivalent: item.key ?? "")
        target = self
        state = item.on ? .on : .off
        if item.key != nil { keyEquivalentModifierMask = .command }
        switch item.mark {
        case let .flag(priority): image = Self.flagImage(priority)
        case let .logo(color, letter): image = Self.logoImage(color, letter)
        case let .dot(color): image = Self.dotImage(color)
        case let .image(picture), let .picture(picture): image = picture
        case .none: break
        }
        setAccessibilityLabel(item.detail.map { "\(item.title), \($0)" } ?? item.title)
    }
    required init(coder: NSCoder) { fatalError() }
    @objc func fire() { run() }
    static func flagImage(_ priority: Int) -> NSImage {
        NSImage(size: NSSize(width: 14, height: 14), flipped: true) { rect in
            EditorTokens.drawFlag(in: rect, color: EditorTokens.priorityColor(priority), filled: priority < 4); return true
        }
    }
    static func logoImage(_ color: NSColor, _ letter: String) -> NSImage {
        NSImage(size: NSSize(width: 16, height: 16), flipped: true) { rect in
            color.setFill(); NSBezierPath(continuousRect: rect, radius: 4.5).fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9, weight: .bold), .foregroundColor: NSColor.white]
            let size = (letter as NSString).size(withAttributes: attrs)
            (letter as NSString).draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attrs)
            return true
        }
    }
    static func dotImage(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in color.setFill(); NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill(); return true }
    }
}

/// The accent capsule «Guardar ↵» (or «Guardar en Todoist ⌘↵»): the editor's one primary action.
public final class EditorSaveButton: NSView {
    public var title: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true; setAccessibilityLabel(title) } }
    public var shortcut: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    public var action: () -> Void
    /// Focus left the button.
    public var onBlur: (() -> Void)?
    public var isEnabled = true { didSet { needsDisplay = true; setAccessibilityEnabled(isEnabled) } }
    private lazy var feedback = ControlFeedback(self, scales: true)
    static let font = NSFont.systemFont(ofSize: 13, weight: .semibold)

    public init(_ title: String = "Guardar", shortcut: String = "↵", action: @escaping () -> Void) {
        self.title = title; self.shortcut = shortcut; self.action = action
        super.init(frame: NSRect(x: 0, y: 0, width: 96, height: EditorTokens.buttonHeight))
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(title)
        _ = feedback
    }
    required init?(coder: NSCoder) { fatalError() }
    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { isEnabled }
    public override var canBecomeKeyView: Bool { isEnabled }
    public override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    public override func resignFirstResponder() -> Bool { needsDisplay = true; onBlur?(); return true }
    public override func drawFocusRingMask() {}
    public override var focusRingMaskBounds: NSRect { .zero }
    var label: String { shortcut.isEmpty ? title : "\(title) \(shortcut)" }
    public override var intrinsicContentSize: NSSize {
        NSSize(width: ceil((label as NSString).size(withAttributes: [.font: Self.font]).width + 32), height: EditorTokens.buttonHeight)
    }
    public override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(continuousRect: bounds, radius: bounds.height / 2)
        (isEnabled ? EditorTokens.accent : EditorTokens.field).setFill(); path.fill()
        feedback.fill(path, .primary)
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: isEnabled ? EditorTokens.onAccent : EditorTokens.muted]
        let size = (label as NSString).size(withAttributes: attrs)
        (label as NSString).draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2), withAttributes: attrs)
        if window?.firstResponder === self { EditorTokens.drawFocus(NSBezierPath(continuousRect: bounds.insetBy(dx: -2, dy: -2), radius: bounds.height / 2 + 2)) }
    }
    public override func mouseDown(with event: NSEvent) { guard isEnabled else { return }; feedback.press(true) }
    public override func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }
        feedback.press(false)
        if bounds.contains(convert(event.locationInWindow, from: nil)) { action() }
    }
    public override func keyDown(with event: NSEvent) {
        guard isEnabled, [36, 76, 49].contains(event.keyCode) else { super.keyDown(with: event); return }
        action()
    }
    public override func accessibilityPerformPress() -> Bool { guard isEnabled else { return false }; action(); return true }
}

extension Motion {
    /// The editor card opens like the focused card of the widget panel: it grows from 0.96 with the «suave» spring and
    /// fades in. Reduce Motion: only the fade (`reveal` drops scale and blur there).
    public static func openEditor(_ card: NSView, anchor: CGPoint = CGPoint(x: 0.5, y: 0)) {
        reveal(card, rise: 0, scale: EditorTokens.entryScale, anchor: anchor, spring: EditorTokens.entry)
    }
    /// A secondary field or a swapped content appears with opacity and blur, 4 pt of rise.
    public static func showEditorField(_ view: NSView, delay: Double = 0) {
        reveal(view, delay: delay, blur: EditorTokens.swapBlur, rise: 4, spring: EditorTokens.swap)
    }
}

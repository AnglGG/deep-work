import AppKit

/// «Editores relajados» (DESIGN.md, 21/12/2026): the tokens shared by the task editor, the block editor and the quick
/// capture, so the three read as one piece. «Cielo»: always dark, ink as the accent.
public enum EditorTokens {
    public static let cardRadius: CGFloat = 28, cardPadding: CGFloat = 20, fieldRadius: CGFloat = 14
    /// Between fields, between chips, before the footer.
    public static let gap: CGFloat = 12, chipGap: CGFloat = 6, footerGap: CGFloat = 18
    public static let chipHeight: CGFloat = 28, buttonHeight: CGFloat = 28

    public static let canvas = Theme.night(0x000000)
    public static let card = Theme.night(0x1F1F21)
    public static let ink = Theme.night(0xF5F5F7)
    /// Secondary text: ≥ 4.5:1 on `card` and on `field` over `card`.
    public static let muted = Theme.night(0x98989D, high: 0xC7C7CC)
    /// Placeholders: ≥ 4.5:1 on `field` (the prototype's first pass failed at 3.29:1 with #8C877F).
    public static let faint = Theme.night(0xA1A1A6, high: 0xC7C7CC)
    /// The fill of a field or a resting chip: no border.
    public static let field = Theme.night(0xFFFFFF, alpha: 0.06, highAlpha: 0.14)
    /// Only in dark (and with more contrast): the card's 1 px edge.
    public static let hairline = Theme.night(0xFFFFFF, alpha: 0.08, highAlpha: 0.45)
    public static let accent = Theme.night(0xF5F5F7)
    public static let onAccent = Theme.night(0x000000)
    /// The only visible outline: around the focused field or control.
    public static let focusRing = Theme.night(0xF5F5F7, alpha: 0.6, highAlpha: 1)
    public static let shadow = Theme.night(0x000000, alpha: 0.55)
    // Status pills: the only colour besides the accent and the destination.
    public static let draftFill = Theme.night(0x3A2F10), draftText = Theme.night(0xF2CF6B)
    public static let okText = Theme.night(0x7BD58F)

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
        case 1: Theme.night(0xFF7066)
        case 2: Theme.night(0xFF9A14)
        case 3: Theme.night(0x5297FF)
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
        if focused { KeyboardFocus.outline(rect, radius: radius, color: focusRing) }
    }
    /// The flag of a priority; 4 is none.
    public static func flag(_ priority: Int) -> NSImage? {
        NSImage(systemSymbolName: priority < 4 ? "flag.fill" : "flag", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [priorityColor(priority)]))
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
        case .deepWork: Theme.night(0xF5F5F7)
        case .todoist: Theme.night(0xF07A6C)
        case .notion: Theme.night(0xD0D0D0)
        case .google: Theme.night(0x79A5FF)
        }
    }
    /// Text on the chosen pill: white in light, carbon in dark (≥ 4.5:1 on each fill).
    public static let onColor = Theme.night(0x141414)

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

/// The system's pull-down button, with a leading mark (a project logo, a priority flag, a colour dot). Its menu is asked for
/// each time it opens; rows can carry a grey detail (the destination of a project) and a ⌘ shortcut. Shared by the
/// editors and the quick capture.
public final class EditorChip: NSPopUpButton, NSMenuDelegate {
    public enum Mark: Equatable {
        case none
        /// A rounded square with a letter (the project's logo stand-in).
        case logo(NSColor, String)
        case image(NSImage)
        /// A full-colour picture (a project's real logo), in a rounded square.
        case picture(NSImage)
        case flag(priority: Int)
        case dot(NSColor)

        public var image: NSImage? {
            switch self {
            case .none: return nil
            case let .image(image): return image
            case let .flag(priority): return EditorTokens.flag(priority)
            case let .dot(color):
                return NSImage(size: NSSize(width: 10, height: 10), flipped: false) { color.setFill(); NSBezierPath(ovalIn: $0.insetBy(dx: 1, dy: 1)).fill(); return true }
            case let .picture(picture):
                return NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
                    NSBezierPath(continuousRect: rect, radius: 4.5).addClip(); picture.draw(in: rect); return true
                }
            case let .logo(color, letter):
                return NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
                    color.setFill(); NSBezierPath(continuousRect: rect, radius: 4.5).fill()
                    let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9, weight: .bold), .foregroundColor: NSColor.white]
                    let size = (letter as NSString).size(withAttributes: attributes)
                    (letter as NSString).draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attributes)
                    return true
                }
            }
        }
    }
    public struct Item {
        public var title: String, detail: String?, key: String?, on: Bool, mark: Mark, action: () -> Void
        public init(_ title: String, detail: String? = nil, key: String? = nil, on: Bool = false, mark: Mark = .none, action: @escaping () -> Void) {
            self.title = title; self.detail = detail; self.key = key; self.on = on; self.mark = mark; self.action = action
        }
    }
    /// What the button says; in a pull-down it is its menu's first item.
    private let face = NSMenuItem()
    public override var title: String {
        get { face.title }
        set { face.title = newValue; synchronizeTitleAndSelectedItem(); invalidateIntrinsicContentSize() }
    }
    public override func isAccessibilityElement() -> Bool { true }
    public override func accessibilityRole() -> NSAccessibility.Role? { .popUpButton }
    public override func accessibilityChildren() -> [Any]? { nil }
    public override func accessibilityValue() -> Any? { title }
    public var mark: Mark { didSet { if mark != oldValue { face.image = mark.image; synchronizeTitleAndSelectedItem(); invalidateIntrinsicContentSize() } } }
    /// nil: it only says something (a project that cannot change here).
    public var items: (() -> [Item])? { didSet { (cell as? NSPopUpButtonCell)?.arrowPosition = items == nil ? .noArrow : .arrowAtBottom; invalidateIntrinsicContentSize() } }
    /// Focus left the chip (an editor saves when focus leaves all of its controls).
    public var onBlur: (() -> Void)?

    public init(_ title: String, mark: Mark = .none, label: String) {
        self.mark = mark
        super.init(frame: .zero, pullsDown: true)
        controlSize = .large; font = .systemFont(ofSize: NSFont.systemFontSize(for: .large))
        autoenablesItems = false
        face.image = mark.image
        menu?.addItem(face); menu?.delegate = self
        self.title = title; setAccessibilityLabel(label)
        (cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        sizeToFit()
    }
    public required init?(coder: NSCoder) { fatalError() }
    public override var acceptsFirstResponder: Bool { isEnabled }
    public override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }
    public override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder(); if resigned { onBlur?() }
        return resigned
    }
    public func menuNeedsUpdate(_ menu: NSMenu) {
        for row in menu.items where row !== face { menu.removeItem(row) }
        for row in (items?() ?? []).map(EditorMenuItem.init) { menu.addItem(row) }
    }

    /// The rows of a chip's menu, on their own (checks).
    public static func menu(_ items: [Item]) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        items.map(EditorMenuItem.init).forEach(menu.addItem)
        return menu
    }
}

/// One menu row that runs its closure.
final class EditorMenuItem: NSMenuItem {
    let run: () -> Void
    init(_ item: EditorChip.Item) {
        run = item.action
        super.init(title: item.title, action: #selector(fire), keyEquivalent: item.key ?? "")
        target = self; state = item.on ? .on : .off
        if item.key != nil { keyEquivalentModifierMask = .command }
        image = item.mark.image
        // The system's own grey text at the right of a row.
        if let detail = item.detail { badge = NSMenuItemBadge(string: detail) }
        setAccessibilityLabel(item.detail.map { "\(item.title), \($0)" } ?? item.title)
    }
    required init(coder: NSCoder) { fatalError() }
    @objc func fire() { run() }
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

import AppKit
import MotionSystem

/// The column's buttons, all the system's (`NSButton` with SF Symbols); a kind says which one.
final class TaskButton: SpokenButton {
    /// `checkbox`: Reminders' circle. `pick`: square checkbox while composing a block. `switchTask`: ▶'s place while a
    /// block runs, ⇄, so it never reads as a second start. `date`: a row's date, or a small calendar without one.
    /// `open`: a row's link. `add` and `menu`: the column's foot. `duration`, `confirm`, `cancelCompose`, `moreOptions`:
    /// block composition controls. `take`: «Asignarme», on a row of nobody's or, `whole`, on its card.
    enum Kind: Equatable {
        case checkbox(done: Bool, small: Bool), pick(Bool), play, switchTask, more, date, text, start(switching: Bool)
        case link, icon(ThemeIcon), open, add, menu, duration(Bool), confirm, cancelCompose, take(whole: Bool), pause
    }
    var kind: Kind { didSet { if kind != oldValue { changed() } } }
    /// Replaces the kind's own colour (a date's urgency, the ink over a coloured row).
    var tint: NSColor? { didSet { if tint != oldValue { changed() } } }
    /// `date` and `open`: the pointer or the focus is on their row. At rest they are only their words: a bezel, even an invisible
    /// one, costs the system some tens of KB, and there is one in each row.
    var lively = false { didSet { if lively != oldValue { changed() } } }
    /// It answers «¿Qué haces a las 13:00?» as the whole row does: to VoiceOver a button, neither a box nor a menu.
    var answers = false { didSet { if answers != oldValue { changed() } } }
    let style: TaskStyle
    var handler: () -> Void
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }

    init(_ kind: Kind, title: String = "", label: String, style: TaskStyle, action: @escaping () -> Void) {
        self.kind = kind; self.style = style; handler = action
        super.init(frame: .zero)
        target = self; self.action = #selector(invoke)
        changes { self.title = title; pending = true }
        setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func invoke() { handler() }
    override var title: String { didSet { if title != oldValue { changed() } } }
    var fittingWidth: CGFloat { ceil(intrinsicContentSize.width) }

    /// Drawn in one go. With the system's own cell AppKit builds views inside every button, and there are two or more in each row:
    /// opening the app waited 20 ms for them. A cell that draws its title, even as the system does, keeps it to one picture.
    override class var cellClass: AnyClass? { get { OnePicture.self } set {} }
    private final class OnePicture: NSButtonCell {
        override func drawTitle(_ title: NSAttributedString, withFrame frame: NSRect, in view: NSView) -> NSRect { super.drawTitle(title, withFrame: frame, in: view) }
    }

    /// Several properties at once: the system's button is set up for all of them together, and only if one changed.
    func changes(_ body: () -> Void) {
        held = true; body(); held = false
        if pending { pending = false; configure() }
    }
    private var held = false, pending = false
    private func changed() { if held { pending = true } else { configure() } }

    /// Each circle, ▶ and «⋯» is the same picture in every row: made once for its colours.
    private struct Symbol: Hashable { var name: String, size: CGFloat, weight: CGFloat, colors: [NSColor]? }
    private static var symbols: [Symbol: NSImage] = [:]

    private func configure() {
        func symbol(_ name: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular, colors: [NSColor]? = nil) {
            let key = Symbol(name: name, size: size, weight: weight.rawValue, colors: colors)
            if Self.symbols[key] == nil {
                var how = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
                if let colors { how = how.applying(.init(paletteColors: colors)) }
                // The hour's inks have no end; the rest are a few.
                if Self.symbols.count >= 64 { Self.symbols = [:] }
                Self.symbols[key] = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(how)
            }
            image = Self.symbols[key]
            imagePosition = title.isEmpty ? .imageOnly : .imageLeading; imageHugsTitle = true
        }
        /// Only words or a symbol until the pointer comes, as a row's actions in the system's lists.
        func quiet(_ size: NSControl.ControlSize) {
            isBordered = true; bezelStyle = .accessoryBarAction; showsBorderOnlyWhileMouseInside = true; controlSize = size
            font = .systemFont(ofSize: NSFont.systemFontSize(for: size)); contentTintColor = tint ?? style.muted
        }
        func push(_ size: NSControl.ControlSize) { isBordered = true; bezelStyle = .push; controlSize = size; font = .systemFont(ofSize: NSFont.systemFontSize(for: size)) }
        setButtonType(.momentaryPushIn)
        // A button that opens a menu opens it on the press, as the system's: press, slide to the choice and let go is one gesture.
        switch kind { case .date, .more, .menu: sendAction(on: .leftMouseDown); default: sendAction(on: .leftMouseUp) }
        switch kind {
        case let .checkbox(done, small):
            isBordered = false; setButtonType(.momentaryChange)
            symbol(done ? "checkmark.circle.fill" : "circle", small ? 15 : 19, .light, colors: done ? [tint == nil ? style.foreground : style.background, tint ?? style.done] : [tint ?? style.control])
            setAccessibilityRole(.checkBox); setAccessibilityValue(done ? 1 : 0)
        case let .pick(selected):
            isBordered = false; setButtonType(.momentaryChange)
            symbol(selected ? "checkmark.square.fill" : "square", 19, selected ? .medium : .light, colors: selected ? [tint == nil ? style.onForeground : style.background, tint ?? style.foreground] : [tint ?? style.control])
            setAccessibilityRole(.checkBox); setAccessibilityValue(selected ? 1 : 0)
        case .play: isBordered = false; symbol("calendar.badge.plus", 17, .medium, colors: [style.foreground])
        case .switchTask: isBordered = false; symbol("arrow.left.arrow.right.circle.fill", 19, colors: [style.foreground, style.soft])
        case .more: isBordered = false; symbol("ellipsis.circle.fill", 19, colors: [style.foreground, style.soft])
        case .date:
            quiet(.regular); isBordered = lively; alignment = .right; setAccessibilityRole(.popUpButton)
            if title.isEmpty { symbol("calendar", 13) } else { imagePosition = .noImage; if tint != nil, tint != style.muted { font = .systemFont(ofSize: 13, weight: .semibold) } }
        case .text: push(.regular)
        case let .start(switching): push(.large); bezelColor = Theme.text; tintProminence = .primary; symbol(switching ? "arrow.left.arrow.right" : "calendar.badge.plus", 11, .semibold)
        case .link: quiet(.small)
        case .open: quiet(.small); isBordered = lively
        case let .icon(icon): quiet(.regular); borderShape = .circle; image = icon.image(size: 14, weight: .medium); imagePosition = .imageOnly
        case .add:
            quiet(.large); symbol("plus", 17, .regular); alignment = .left; font = .systemFont(ofSize: 15)
            // The plus under the rows' circles, the words under their titles.
            if let plus = image {
                let wide = NSImage(size: NSSize(width: plus.size.width + 11, height: plus.size.height), flipped: false) { _ in plus.draw(in: NSRect(origin: .zero, size: plus.size)); return true }
                wide.isTemplate = true; image = wide
            }
        case .menu: quiet(.large); symbol("chevron.down", 10, .bold); imagePosition = .imageTrailing; font = .systemFont(ofSize: 15); setAccessibilityRole(.popUpButton)
        case let .duration(selected):
            if selected {
                setButtonType(.pushOnPushOff); isBordered = true; bezelStyle = .push; controlSize = .small; state = .on
                font = .systemFont(ofSize: 12, weight: .semibold); imagePosition = .noImage; showsBorderOnlyWhileMouseInside = false
                bezelColor = tint; contentTintColor = nil
            } else {
                quiet(.small); font = .systemFont(ofSize: 12, weight: .medium); imagePosition = .noImage
                bezelColor = nil; contentTintColor = style.muted
            }
            setAccessibilityRole(.radioButton); setAccessibilityValue(selected ? 1 : 0)
        case .confirm:
            push(.regular); bezelColor = Theme.text; tintProminence = .primary; imagePosition = .noImage
            keyEquivalent = "\r"; keyEquivalentModifierMask = .command
            font = .systemFont(ofSize: 13, weight: .semibold)
        case let .take(whole):
            push(whole ? .large : .small); borderShape = .capsule; imagePosition = .noImage
            font = .systemFont(ofSize: whole ? 13 : 12, weight: .semibold)
            if whole { bezelColor = Theme.text; tintProminence = .primary; keyEquivalent = "\r"; keyEquivalentModifierMask = [] }
        // The system's bezels let the colour behind through and cannot be read on it: its row draws the capsule.
        case .pause: isBordered = false; imagePosition = .noImage; font = .systemFont(ofSize: 13, weight: .semibold); contentTintColor = Theme.white
        case .cancelCompose:
            quiet(.regular); imagePosition = .noImage; bezelColor = nil
            font = .systemFont(ofSize: 13, weight: .medium); contentTintColor = style.muted
        }
        if answers { setAccessibilityRole(.button); setAccessibilityValue(nil) }
    }
}

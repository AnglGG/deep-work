import AppKit
import MotionSystem

/// «Despierto», the notch's third tab (`ShellNotchFeed.keepAwake`): one switch, how long, whether the screen may turn
/// off, and one line about the lid. The lid is part of «on», never a separate choice. The view owns no power state and
/// no timer: it draws the feed and answers through `ShellNotchEvents.keepAwake*`.
///
///     Mantener despierto                               (  ●)
///     Activo · hasta las 15:40
///     [Sin límite] [30 min] [1 h] [2 h] [4 h] [Este bloque]
///     ☐ Dejar que la pantalla se apague
///     Puedes cerrar la tapa: seguirá trabajando.
final class NotchKeepAwakeView: NSView {
    static let height: CGFloat = 156
    var content = ShellNotchKeepAwake() { didSet { if oldValue != content { contentChanged(old: oldValue) } } }
    var toggled: (Bool) -> Void = { _ in }
    var chose: (Int) -> Void = { _ in }
    var displaySleepsChanged: (Bool) -> Void = { _ in }
    let toggle = NotchSwitch()
    let displaySleeps = NotchCheckRow()
    private(set) var chips: [NotchChip] = []
    private var titleText: NotchAccessibleText?, statusText: NotchAccessibleText?, noteText: NotchAccessibleText?
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        toggle.target = self; toggle.action = #selector(switchPressed)
        toggle.setAccessibilityLabel(ShellNotchKeepAwake.title)
        displaySleeps.target = self; displaySleeps.action = #selector(displayPressed)
        addSubview(toggle); addSubview(displaySleeps)
        contentChanged(old: nil)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }

    var titleRect: NSRect { NSRect(x: 0, y: 2, width: bounds.width - 60, height: 20) }
    var statusRect: NSRect { NSRect(x: 0, y: 24, width: bounds.width - 60, height: 17) }
    var chipsTop: CGFloat { 54 }
    var noteRect: NSRect { NSRect(x: 0, y: 128, width: bounds.width, height: 17) }

    private func contentChanged(old: ShellNotchKeepAwake?) {
        toggle.isOn = content.on
        displaySleeps.caption = ShellNotchKeepAwake.displaySleepsTitle; displaySleeps.isOn = content.displaySleeps
        if old?.durations != content.durations {
            chips.forEach { $0.removeFromSuperview() }
            chips = content.durations.enumerated().map { index, label in
                let chip = NotchChip(); chip.caption = label; chip.tag = index
                chip.target = self; chip.action = #selector(chipPressed(_:)); addSubview(chip); return chip
            }
        }
        for chip in chips {
            chip.selected = chip.tag == content.selected
            chip.active = content.on
            chip.setAccessibilityLabel("Mantener despierto: " + chip.caption)
            chip.setAccessibilityValue(chip.selected && content.on ? "seleccionada" : nil)
        }
        needsLayout = true; needsDisplay = true
    }

    override func layout() {
        super.layout()
        toggle.frame = NSRect(x: bounds.width - 44, y: 8, width: 44, height: 26)
        var x: CGFloat = 0
        for chip in chips {
            let width = chip.fittingWidth
            chip.frame = NSRect(x: x, y: chipsTop, width: width, height: 28); x += width + 6
        }
        displaySleeps.frame = NSRect(x: -2, y: 94, width: min(bounds.width, displaySleeps.fittingWidth), height: 24)
    }

    override func draw(_ dirtyRect: NSRect) {
        NotchText.draw(ShellNotchKeepAwake.title, in: titleRect, size: 15, weight: .semibold)
        NotchText.draw(content.status, in: statusRect, size: 12, weight: .medium, alpha: content.on ? 1 : 0.6,
                       color: content.on ? Theme.ok : Theme.white)
        NotchText.draw(content.note, in: noteRect, size: 12, weight: .regular, alpha: content.noteWarns ? 1 : 0.6,
                       color: content.noteWarns ? Theme.warnText : Theme.white)
    }

    @objc private func switchPressed() { toggled(!content.on) }
    @objc private func chipPressed(_ chip: NotchChip) { chose(chip.tag) }
    @objc private func displayPressed() { displaySleepsChanged(!content.displaySleeps) }

    /// Tab order: the switch, the durations, the screen option.
    var keyViews: [NSView] { ([toggle] + chips + [displaySleeps]).filter { !$0.isHidden } }
    /// VoiceOver: the title and status as texts, the controls, then the note.
    var accessibleChildren: [Any] {
        func text(_ existing: inout NotchAccessibleText?, _ value: String, _ rect: NSRect) -> NotchAccessibleText {
            let element = existing ?? NotchAccessibleText(view: self); existing = element
            element.update(value, rect: rect); return element
        }
        return [text(&titleText, ShellNotchKeepAwake.title, titleRect), text(&statusText, content.status, statusRect)]
            + keyViews + [text(&noteText, content.note, noteRect)]
    }
}

/// The tab's on/off: a 44×26 track, green and knob right when on.
final class NotchSwitch: SpokenButton {
    var isOn = false { didSet { if oldValue != isOn { needsDisplay = true; setAccessibilityValue(isOn ? 1 : 0) } } }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { NotchKeyboard.accepts(self) }
    override var canBecomeKeyView: Bool { NotchKeyboard.accepts(self) }
    override var needsPanelToBecomeKey: Bool { false }
    override func keyDown(with event: NSEvent) { if !NotchKeyboard.activate(self, event) { super.keyDown(with: event) } }
    init() {
        super.init(frame: .zero)
        isBordered = false; title = ""; setButtonType(.momentaryChange)
        setAccessibilityRole(.checkBox); setAccessibilityValue(0)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        let track = NSRect(x: 0, y: (bounds.height - 26) / 2, width: 44, height: 26)
        let alpha: CGFloat = isHighlighted ? 0.75 : 1
        (isOn ? Theme.ok : Theme.white.withAlphaComponent(0.22)).withAlphaComponent(isOn ? alpha : 0.22 * alpha).setFill()
        NSBezierPath(roundedRect: track, xRadius: 13, yRadius: 13).fill()
        let knob = NSRect(x: isOn ? track.maxX - 24 : track.minX + 2, y: track.minY + 2, width: 22, height: 22)
        NSColor.white.setFill(); NSBezierPath(ovalIn: knob).fill()
        if NotchKeyboard.showsFocus(self) {
            NSColor.white.setStroke(); let ring = NSBezierPath(roundedRect: track.insetBy(dx: -2, dy: -2), xRadius: 15, yRadius: 15)
            ring.lineWidth = 1.5; ring.stroke()
        }
    }
}

/// A duration: a quiet pill; the chosen one is white with black ink while «Mantener despierto» is on, outlined while off.
final class NotchChip: SpokenButton {
    var caption = "" { didSet { needsDisplay = true } }
    var selected = false { didSet { if oldValue != selected { needsDisplay = true } } }
    var active = false { didSet { if oldValue != active { needsDisplay = true } } }
    static let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
    var fittingWidth: CGFloat { ceil((caption as NSString).size(withAttributes: [.font: Self.font]).width) + 24 }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { NotchKeyboard.accepts(self) }
    override var canBecomeKeyView: Bool { NotchKeyboard.accepts(self) }
    override var needsPanelToBecomeKey: Bool { false }
    override func keyDown(with event: NSEvent) { if !NotchKeyboard.activate(self, event) { super.keyDown(with: event) } }
    init() {
        super.init(frame: .zero)
        isBordered = false; title = ""; setButtonType(.momentaryChange); setAccessibilityRole(.radioButton)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        let press: CGFloat = isHighlighted ? 0.7 : 1
        let filled = selected && active
        if filled { Theme.white.withAlphaComponent(0.92 * press).setFill(); shape.fill() }
        else { Theme.white.withAlphaComponent(0.1 * press).setFill(); shape.fill() }
        if selected && !active { Theme.white.withAlphaComponent(0.55).setStroke(); shape.lineWidth = 1; shape.stroke() }
        let ink: NSColor = filled ? .black : Theme.white.withAlphaComponent(selected ? 1 : 0.78)
        let size = (caption as NSString).size(withAttributes: [.font: Self.font])
        (caption as NSString).draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
                                   withAttributes: [.font: Self.font, .foregroundColor: ink.withAlphaComponent(ink.alphaComponent * press)])
        if NotchKeyboard.showsFocus(self) {
            (filled ? NSColor.black : NSColor.white).setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: bounds.height / 2 - 1.5, yRadius: bounds.height / 2 - 1.5)
            ring.lineWidth = 1.5; ring.stroke()
        }
    }
}

/// «☐ Dejar que la pantalla se apague»: a rounded box with a check and its words, the whole row pressable.
final class NotchCheckRow: SpokenButton {
    var isOn = false { didSet { if oldValue != isOn { needsDisplay = true; setAccessibilityValue(isOn ? 1 : 0) } } }
    var caption = "" { didSet { needsDisplay = true; setAccessibilityLabel(caption) } }
    static let font = NSFont.systemFont(ofSize: 13, weight: .medium)
    var fittingWidth: CGFloat { ceil((caption as NSString).size(withAttributes: [.font: Self.font]).width) + 2 + 18 + 8 + 4 }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { NotchKeyboard.accepts(self) }
    override var canBecomeKeyView: Bool { NotchKeyboard.accepts(self) }
    override var needsPanelToBecomeKey: Bool { false }
    override func keyDown(with event: NSEvent) { if !NotchKeyboard.activate(self, event) { super.keyDown(with: event) } }
    init() {
        super.init(frame: .zero)
        isBordered = false; setButtonType(.momentaryChange); setAccessibilityRole(.checkBox); setAccessibilityValue(0)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func draw(_ dirtyRect: NSRect) {
        let box = NSRect(x: 2, y: (bounds.height - 18) / 2, width: 18, height: 18)
        let shape = NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5)
        let press: CGFloat = isHighlighted ? 0.7 : 1
        if isOn {
            Theme.white.withAlphaComponent(0.92 * press).setFill(); shape.fill()
            let check = NSBezierPath(); check.move(to: NSPoint(x: box.minX + 4.5, y: box.midY + 0.5))
            check.line(to: NSPoint(x: box.minX + 7.8, y: box.maxY - 4.5)); check.line(to: NSPoint(x: box.maxX - 4, y: box.minY + 4.5))
            check.lineWidth = 2; check.lineCapStyle = .round; check.lineJoinStyle = .round; NSColor.black.setStroke(); check.stroke()
        } else {
            Theme.white.withAlphaComponent(0.55 * press).setStroke(); shape.lineWidth = 1.5; shape.stroke()
        }
        let size = (caption as NSString).size(withAttributes: [.font: Self.font])
        (caption as NSString).draw(at: NSPoint(x: box.maxX + 8, y: (bounds.height - size.height) / 2),
                                   withAttributes: [.font: Self.font, .foregroundColor: Theme.white.withAlphaComponent(0.9 * press)])
        if NotchKeyboard.showsFocus(self) {
            NSColor.white.setStroke(); let ring = NSBezierPath(roundedRect: box.insetBy(dx: -2, dy: -2), xRadius: 6, yRadius: 6)
            ring.lineWidth = 1.5; ring.stroke()
        }
    }
}

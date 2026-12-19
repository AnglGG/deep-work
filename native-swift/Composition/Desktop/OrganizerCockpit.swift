import AppKit
import MotionSystem
import PlannerUI

/// Cabina de foco (diseño B, modo acompañado): while a block runs it covers the calendar card with the block's
/// intention, a large countdown, the block's tasks (click or 1–9 makes one the active task, its circle completes it) and
/// Pausar · Terminar · Ver el día. When the block ends (here, ⌘. or the notch) it turns into the closing strip: each task
/// with Hecha · Parcial · No already chosen from what happened, «Seguir» and «Cerrar bloque ↵». The column stays visible
/// so a task can still be dropped into the block. Always dark (Dark Cockpit), in both themes.
struct OrganizerCockpitModel: Equatable {
    struct Row: Equatable { var id: String; var title: String; var seconds: TimeInterval; var active: Bool; var done: Bool }
    struct Closing: Equatable { var id: String; var title: String; var seconds: TimeInterval; var outcome: PlannerBlockTask.Outcome }
    var blockID: String
    /// «14:00–15:30 · Escribir memoria».
    var intent: String
    var remaining: TimeInterval, total: TimeInterval
    var paused = false
    var rows: [Row] = []
    /// Non-nil: the block ended and waits for its outcomes.
    var closing: [Closing]? = nil
}

final class OrganizerCockpitView: NSView {
    static let background = Theme.color(0x141416, 0x000000)
    static let ink = Theme.color(0xEDEDEA, 0xEDEDEA)
    static let ink2 = Theme.color(0xA3A39E, 0x8E8E89, high: 0xCFCFCB, highDark: 0xCFCFCB)
    static let track = Theme.color(0x2C2C2A, 0x232322, high: 0x62625E, highDark: 0x62625E)
    static let timerFont = NSFont.monospacedDigitSystemFont(ofSize: 104, weight: .thin)

    var model: OrganizerCockpitModel? { didSet { if model != oldValue { rebuild() } } }
    /// Seconds left and each task's seconds, asked every second while the cockpit shows (the session's real clock).
    var clock: () -> (remaining: TimeInterval, seconds: [String: TimeInterval])? = { nil }
    var onPick: (String) -> Void = { _ in }
    var onDone: (String) -> Void = { _ in }
    var onPause: () -> Void = {}
    var onFinish: () -> Void = {}
    var onDay: () -> Void = {}
    var onContinue: () -> Void = {}
    var onClose: ([String: PlannerBlockTask.Outcome]) -> Void = { _ in }

    let intent = OrganizerCockpitView.label(13, .regular)
    let timer = NSTextField(labelWithString: "")
    let progress = OrganizerCockpitBar()
    let note = OrganizerCockpitView.label(13, .regular)
    private(set) var rowViews: [OrganizerCockpitRow] = []
    private(set) var outcomeViews: [(id: String, control: NSSegmentedControl, title: NSTextField, time: NSTextField)] = []
    let pause = OrganizerCockpitButton("Pausar  ⌘P")
    let finish = OrganizerCockpitButton("Terminar  ⌘.")
    let day = OrganizerCockpitButton("Ver el día  esc", quiet: true)
    let keep = OrganizerCockpitButton("Seguir", quiet: true)
    let close = OrganizerCockpitButton("Cerrar bloque  ↵", primary: true)
    private var ticker: Timer?

    static func label(_ size: CGFloat, _ weight: NSFont.Weight) -> NSTextField {
        let field = NSTextField(labelWithString: "")
        field.font = .systemFont(ofSize: size, weight: weight); field.textColor = ink2; field.alignment = .center
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        timer.font = Self.timerFont; timer.textColor = Self.ink; timer.alignment = .center
        timer.setAccessibilityRole(.staticText)
        for view in [intent, timer, progress, note, pause, finish, day, keep, close] as [NSView] { addSubview(view) }
        pause.handler = { [weak self] in self?.onPause() }
        finish.handler = { [weak self] in self?.onFinish() }
        day.handler = { [weak self] in self?.onDay() }
        keep.handler = { [weak self] in self?.onContinue() }
        close.handler = { [weak self] in self?.closeBlock() }
        note.stringValue = "Así queda cada tarea. Corrige solo lo que no cuadre."
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Bloque en foco")
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { !isHidden }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Theme.cgColor(Self.background, for: effectiveAppearance) }

    // MARK: content

    private func rebuild() {
        guard let model else { stopTicking(); return }
        intent.stringValue = model.intent + (model.paused ? " · en pausa" : "")
        pause.title = model.paused ? "Reanudar  ⌘P" : "Pausar  ⌘P"
        let closing = model.closing != nil
        for view in [pause, finish, day] as [NSView] { view.isHidden = closing }
        for view in [keep, close, note] as [NSView] { view.isHidden = !closing }
        rowViews.forEach { $0.removeFromSuperview() }
        rowViews = closing ? [] : model.rows.enumerated().map { index, row in
            let view = OrganizerCockpitRow(row, key: index < 9 ? String(index + 1) : nil)
            view.onPick = { [weak self] in self?.onPick(row.id) }
            view.onDone = { [weak self] in self?.onDone(row.id) }
            addSubview(view); return view
        }
        let chosen = Dictionary(outcomeViews.map { ($0.id, $0.control.selectedSegment) }, uniquingKeysWith: { a, _ in a })
        outcomeViews.forEach { $0.control.removeFromSuperview(); $0.title.removeFromSuperview(); $0.time.removeFromSuperview() }
        outcomeViews = (model.closing ?? []).map { entry in
            let control = NSSegmentedControl(labels: ["Hecha", "Parcial", "No"], trackingMode: .selectOne, target: nil, action: nil)
            control.selectedSegment = chosen[entry.id] ?? [.complete: 0, .partial: 1, .missed: 2][entry.outcome] ?? 2
            control.setAccessibilityLabel("Resultado de «\(entry.title)»")
            control.appearance = NSAppearance(named: .darkAqua)
            let title = Self.label(15, .semibold); title.stringValue = entry.title; title.textColor = Self.ink; title.alignment = .left
            let time = Self.label(12, .regular); time.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); time.alignment = .right
            time.stringValue = Self.duration(entry.seconds)
            for view in [title, time, control] as [NSView] { addSubview(view) }
            return (entry.id, control, title, time)
        }
        tick()
        if closing { stopTicking() } else { startTicking() }
        needsLayout = true
    }

    /// The live part: countdown, progress and each task's time (every second while visible).
    func tick() {
        guard let model else { return }
        let live = model.closing == nil ? clock() : nil
        let remaining = live?.remaining ?? model.remaining
        timer.stringValue = Self.countdown(remaining)
        progress.fraction = model.total > 0 ? CGFloat(1 - remaining / model.total) : 0
        if let seconds = live?.seconds { for view in rowViews { view.seconds = seconds[view.row.id] ?? view.row.seconds } }
        // VoiceOver hears the minutes, not every second.
        let minutes = Int(ceil(remaining / 60))
        timer.setAccessibilityLabel("Quedan \(minutes) min del bloque")
    }

    private func startTicking() {
        guard ticker == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common); ticker = timer
    }
    private func stopTicking() { ticker?.invalidate(); ticker = nil }
    override func viewDidHide() { super.viewDidHide(); stopTicking() }
    override func viewDidUnhide() { super.viewDidUnhide(); if model?.closing == nil, model != nil { startTicking() } }
    override func removeFromSuperview() { stopTicking(); super.removeFromSuperview() }

    /// The outcome chosen for each task (index 0 Hecha, 1 Parcial, 2 No).
    var outcomes: [String: PlannerBlockTask.Outcome] {
        Dictionary(outcomeViews.map { ($0.id, [PlannerBlockTask.Outcome.complete, .partial, .missed][max(0, min(2, $0.control.selectedSegment))]) },
                   uniquingKeysWith: { a, _ in a })
    }
    func closeBlock() { onClose(outcomes) }

    // MARK: keys: 1–9 pick a task, esc shows the day, ↵ closes the block

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags.isEmpty, let model else { super.keyDown(with: event); return }
        if event.keyCode == 53 { onDay(); return }
        if model.closing != nil, event.keyCode == 36 || event.keyCode == 76 { closeBlock(); return }
        if model.closing == nil, let digit = Int(event.charactersIgnoringModifiers ?? ""), (1...9).contains(digit), digit <= model.rows.count {
            onPick(model.rows[digit - 1].id); return
        }
        super.keyDown(with: event)
    }

    // MARK: layout

    override func layout() {
        super.layout()
        let width = min(520, bounds.width - 64), x = (bounds.width - width) / 2
        let closing = model?.closing != nil
        // Closing: no countdown (it ended); the intention, the note and each task's outcome.
        timer.isHidden = closing; progress.isHidden = closing
        var blocks: [(NSView, CGFloat)] = closing ? [(intent, 18)] : [(intent, 18), (timer, 124), (progress, 2)]
        if closing {
            blocks.append((note, 18))
            for entry in outcomeViews { blocks.append((entry.control, 28)) }
        } else {
            for row in rowViews { blocks.append((row, OrganizerCockpitRow.height)) }
        }
        let gaps: CGFloat = 20, buttonsHeight: CGFloat = 32
        let content = blocks.reduce(0) { $0 + $1.1 } + CGFloat(blocks.count) * gaps + buttonsHeight
        var y = max(24, (bounds.height - content) / 2)
        for (view, height) in blocks {
            if let entry = outcomeViews.first(where: { $0.control === view }) {
                let segmentWidth: CGFloat = 220
                entry.control.frame = NSRect(x: x + width - segmentWidth, y: y, width: segmentWidth, height: height)
                entry.time.frame = NSRect(x: x + width - segmentWidth - 72, y: y + 6, width: 64, height: 16)
                entry.title.frame = NSRect(x: x, y: y + 4, width: max(0, width - segmentWidth - 80), height: 20)
            } else if view === progress {
                view.frame = NSRect(x: x + width * 0.1, y: y, width: width * 0.8, height: height)
            } else {
                view.frame = NSRect(x: x, y: y, width: width, height: height)
            }
            y += height + gaps
        }
        let buttons = model?.closing != nil ? [keep, close] : [pause, finish, day]
        let total = buttons.reduce(0) { $0 + $1.fittingWidth } + CGFloat(buttons.count - 1) * 10
        var bx = (bounds.width - total) / 2
        for button in buttons { button.frame = NSRect(x: bx, y: y, width: button.fittingWidth, height: buttonsHeight); bx += button.fittingWidth + 10 }
    }

    override func accessibilityChildren() -> [Any]? {
        var children: [Any] = [intent, timer]
        children += rowViews
        for entry in outcomeViews { children += [entry.title, entry.time, entry.control] }
        children += ([pause, finish, day, keep, close] as [NSView]).filter { !$0.isHidden }
        return children
    }

    static func countdown(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        return total >= 3600 ? String(format: "%d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60) : String(format: "%d:%02d", total / 60, total % 60)
    }
    /// Time on a task, never read as a clock time: «0 min», «25 min», «1 h 05».
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        return minutes < 60 ? "\(minutes) min" : String(format: "%d h %02d", minutes / 60, minutes % 60)
    }
}

/// One task of the running block: its circle completes it, its title makes it the active task.
final class OrganizerCockpitRow: NSView {
    static let height: CGFloat = 40
    let row: OrganizerCockpitModel.Row
    var seconds: TimeInterval { didSet { time.stringValue = OrganizerCockpitView.duration(seconds) } }
    var onPick: () -> Void = {}, onDone: () -> Void = {}
    let check = OrganizerCockpitButton("", check: true)
    let title: OrganizerCockpitButton
    let time = OrganizerCockpitView.label(12, .regular)
    let key = OrganizerCockpitView.label(11, .medium)

    init(_ row: OrganizerCockpitModel.Row, key: String?) {
        self.row = row; seconds = row.seconds
        title = OrganizerCockpitButton(row.title, plainText: true)
        super.init(frame: .zero)
        wantsLayer = true; layer?.cornerRadius = 10
        check.checked = row.done
        check.setAccessibilityLabel((row.done ? "Reabrir «" : "Completar «") + row.title + "»")
        title.bold = row.active; title.strike = row.done
        title.setAccessibilityLabel((row.active ? "Ahora: " : "Hacer ahora: ") + row.title + (key.map { ", tecla \($0)" } ?? ""))
        time.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular); time.alignment = .right
        time.stringValue = OrganizerCockpitView.duration(row.seconds)
        self.key.stringValue = key ?? ""
        check.handler = { [weak self] in self?.onDone() }
        title.handler = { [weak self] in self?.onPick() }
        for view in [check, title, time, self.key] as [NSView] { addSubview(view) }
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = row.active ? Theme.cgColor(OrganizerCockpitView.track, for: effectiveAppearance) : NSColor.clear.cgColor
    }
    override func layout() {
        super.layout()
        let h = bounds.height
        check.frame = NSRect(x: 10, y: (h - 24) / 2, width: 24, height: 24)
        key.frame = NSRect(x: bounds.width - 26, y: (h - 14) / 2, width: 16, height: 14)
        time.frame = NSRect(x: key.frame.minX - 70, y: (h - 16) / 2, width: 62, height: 16)
        title.frame = NSRect(x: check.frame.maxX + 8, y: 4, width: max(0, time.frame.minX - check.frame.maxX - 16), height: h - 8)
    }
    override func accessibilityChildren() -> [Any]? { [check, title, time] }
}

/// The cockpit's buttons: quiet capsules on the dark ground, a light primary for «Cerrar bloque», a plain text button
/// for a task title and the completion circle. Each draws its own focus ring (keyboard reach).
final class OrganizerCockpitButton: NSButton {
    var handler: () -> Void = {}
    var primary = false, quiet = false, plainText = false, isCheck = false
    var checked = false { didSet { needsDisplay = true } }
    var bold = false { didSet { needsDisplay = true } }
    var strike = false { didSet { needsDisplay = true } }
    override var acceptsFirstResponder: Bool { isEnabled && !isHidden }

    init(_ title: String, primary: Bool = false, quiet: Bool = false, plainText: Bool = false, check: Bool = false) {
        super.init(frame: .zero)
        self.primary = primary; self.quiet = quiet; self.plainText = plainText; isCheck = check
        self.title = title; isBordered = false; target = self; action = #selector(invoke)
        setButtonType(.momentaryChange); focusRingType = .exterior
        setAccessibilityLabel(title.replacingOccurrences(of: "  ", with: ", "))
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc func invoke() { handler() }
    var font13: NSFont { .systemFont(ofSize: plainText ? 15 : 13, weight: primary || bold ? .semibold : .regular) }
    var fittingWidth: CGFloat { ceil((title as NSString).size(withAttributes: [.font: font13]).width) + 32 }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: isCheck ? 12 : 8, yRadius: isCheck ? 12 : 8).fill() }
    override func draw(_ dirtyRect: NSRect) {
        if isCheck {
            let ring = NSBezierPath(ovalIn: NSRect(x: 3, y: 3, width: 18, height: 18)); ring.lineWidth = 1.5
            OrganizerCockpitView.ink2.setStroke(); ring.stroke()
            if checked { OrganizerCockpitView.ink2.setFill(); NSBezierPath(ovalIn: NSRect(x: 6, y: 6, width: 12, height: 12)).fill() }
            return
        }
        if !plainText && !quiet {
            (primary ? OrganizerCockpitView.ink : OrganizerCockpitView.track).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        }
        let color = primary ? OrganizerCockpitView.background : quiet ? OrganizerCockpitView.ink2 : OrganizerCockpitView.ink
        var attributes: [NSAttributedString.Key: Any] = [.font: font13, .foregroundColor: color]
        if strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        let text = title as NSString, size = text.size(withAttributes: attributes)
        let x = plainText ? 0 : (bounds.width - size.width) / 2
        text.draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2), withAttributes: attributes)
    }
    override var isFlipped: Bool { true }
}

/// The hairline of the block's progress.
final class OrganizerCockpitBar: NSView {
    var fraction: CGFloat = 0 { didSet { if fraction != oldValue { needsDisplay = true } } }
    override func draw(_ dirtyRect: NSRect) {
        OrganizerCockpitView.track.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 1, yRadius: 1).fill()
        OrganizerCockpitView.ink.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: bounds.width * max(0, min(1, fraction)), height: bounds.height), xRadius: 1, yRadius: 1).fill()
    }
}

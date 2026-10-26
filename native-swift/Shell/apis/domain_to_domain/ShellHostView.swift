import AppKit

public final class ShellHostView: NSView {
    let header = ShellHeader()
    let slots: ShellSlots
    var navigate: (ShellDestination) -> Void = { _ in }
    var perform: (ShellAction) -> Void = { _ in }
    var options: () -> Void = {}
    public var presentationsAllowed = false
    public var soundRequested: () -> Void = {}
    var undo: () -> Void = {}

    public var sessionOverlayPresented = false { didSet { if sessionOverlayPresented != oldValue { needsLayout = true } } }
    var selected: ShellDestination = .session
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var soundGeneration = 0, soundClosing = false
    var dark = false
    var deepTotal = 0, total = 0
    var buttons: [ShellButton] = []
    let mini = ShellButton("") {}
    let music = ShellButton("♪ Música      ⌄") {}
    let more = ShellButton("⋯") {}
    let undoButton = ShellButton("Deshacer") {}
    let notice = NSTextField(labelWithString: "")
    let soundOverlay: ShellSoundOverlay
    public var soundPresented: Bool { !soundOverlay.isHidden && !soundClosing }
    public override var isFlipped: Bool { true }
    init(slots: ShellSlots) {
        self.slots = slots
        soundOverlay = ShellSoundOverlay(content: slots.sound.view)
        super.init(frame: NSRect(x: 0, y: 0, width: 560, height: 660))
        for content in [slots.session, slots.history, slots.calendar] { addSubview(content.view) }
        header.shell = self; addSubview(header)
        for (index, title) in ["Sesión", "Historial", "Calendario"].enumerated() {
            let button = ShellButton(title) { [weak self] in self?.navigate(ShellDestination(rawValue: index)!) }
            button.identifier = NSUserInterfaceItemIdentifier("shell-" + title)
            buttons.append(button); addSubview(button)
        }
        mini.invoke = { [weak self] in self?.perform(.show) }
        music.invoke = { [weak self] in self?.showSound() }; music.capsule = true; music.music = true
        more.setAccessibilityLabel("Opciones")
        music.setAccessibilityLabel("Sonido y música")
        more.invoke = { [weak self] in self?.options() }
        undoButton.invoke = { [weak self] in self?.undo() }; undoButton.isHidden = true
        notice.font = .systemFont(ofSize: 11); notice.alignment = .center
        for view in [mini, music, more, notice, undoButton] { addSubview(view) }
        soundOverlay.isHidden = true
        soundOverlay.dismiss = { [weak self] in self?.closeSound() }
        addSubview(soundOverlay, positioned: .below, relativeTo: music)
        select(.session)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    func select(_ target: ShellDestination) {
        let changed = selected != target
        releaseHiddenFocus(target)
        selected = target
        for (index, content) in [slots.session, slots.history, slots.calendar].enumerated() {
            content.view.layer?.removeAnimation(forKey: "reveal")
            content.view.isHidden = index != target.rawValue; buttons[index].selected = index == target.rawValue
            buttons[index].setAccessibilityValue(index == target.rawValue)
            if changed && index == target.rawValue { transition(content.view, to: 1, duration: 0.12) }
        }
        needsLayout = true; needsDisplay = true
    }
    public func closeSound() {
        soundGeneration += 1; soundClosing = true; soundOverlay.closing = true
        let generation = soundGeneration
        transition(soundOverlay, to: 0, duration: 0.1)
        if reduceMotion() || window?.isVisible != true { finishSoundDismissal(generation: generation) }
        else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.finishSoundDismissal(generation: generation)
        } }
        window?.makeFirstResponder(music)
    }
    public func presentSound() { if !soundPresented { showSound() } }
    func showSound() {
        if soundPresented { closeSound(); return }
        slots.sound.refresh()
        soundRequested()
        soundGeneration += 1; soundClosing = false; soundOverlay.closing = false
        soundOverlay.isHidden = false
        transition(soundOverlay, to: 1, duration: 0.14)
        needsLayout = true
        window?.makeFirstResponder(soundOverlay)
    }
    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard let host, host.appearance == .system else { return }
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if host.systemDark != dark { host.systemDark = dark }
    }
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let host = host, host.handleKey(event, editingText: window?.firstResponder is NSTextView, protectsSession: host.shortcutsProtected()) { return true }
        return super.performKeyEquivalent(with: event)
    }
    public var modalContent: () -> NSView? = { nil }
    weak var host: ShellHost?
}

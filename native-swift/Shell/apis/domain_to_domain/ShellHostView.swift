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

    /// One screen and one AI: the content in the calendar slot (the organizer) fills the window; no tabs, header,
    /// music or mini timer. Notices float at the bottom as a dark toast.
    public internal(set) var singleScreen = false { didSet { applySingleScreen() } }
    let toast = ShellToast()
    /// Single screen: the height at the bottom of the window the toast must clear (the organizer's legend strip), so
    /// it floats over the content above it and nothing shows under it. Read on each layout; 0 keeps the 16 px margin.
    public var toastClearance: () -> CGFloat = { 0 }
    public var sessionOverlayPresented = false { didSet { if sessionOverlayPresented != oldValue { needsLayout = true } } }
    var selected: ShellDestination = .session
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
    let selection = ShellSelection()
    public var soundPresented: Bool { !soundOverlay.isHidden && !soundClosing }
    public override var isFlipped: Bool { true }
    init(slots: ShellSlots) {
        self.slots = slots
        soundOverlay = ShellSoundOverlay(content: slots.sound.view)
        super.init(frame: NSRect(x: 0, y: 0, width: 560, height: 660))
        for content in [slots.session, slots.history, slots.calendar] { addSubview(content.view) }
        header.shell = self; addSubview(header); addSubview(selection)
        for (index, title) in ["Sesión", "Historial", "Calendario"].enumerated() {
            let button = ShellButton(title) { [weak self] in self?.navigate(ShellDestination(rawValue: index)!) }
            button.drawsSelection = false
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
        toast.isHidden = true; addSubview(toast)
        for view in [mini, music, more, notice, undoButton] { addSubview(view) }
        soundOverlay.isHidden = true
        soundOverlay.dismiss = { [weak self] in self?.closeSound() }
        addSubview(soundOverlay, positioned: .below, relativeTo: music)
        select(.session)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    func applySingleScreen() {
        let legacy: [NSView] = [slots.session.view, slots.history.view, header, selection, more, music, mini, soundOverlay] + buttons
        if singleScreen {
            // Unmount unused legacy chrome and hidden tab trees so CoreAnimation never allocates backing layers for them.
            for view in legacy { view.isHidden = true; view.removeFromSuperview() }
        } else {
            for view in [slots.session.view, slots.history.view] where view.superview == nil {
                addSubview(view, positioned: .below, relativeTo: slots.calendar.view)
            }
            for view in [header, selection] + buttons + [mini, music, more] where view.superview == nil {
                addSubview(view)
            }
            if soundOverlay.superview == nil { addSubview(soundOverlay, positioned: .below, relativeTo: music) }
            for view in [header, selection, more, music] as [NSView] + buttons { view.isHidden = false }
            select(selected)
        }
        undoButton.plain = singleScreen
        if !singleScreen { layer?.backgroundColor = nil }
        needsLayout = true; needsDisplay = true
    }
    func select(_ target: ShellDestination) {
        let changed = selected != target
        releaseHiddenFocus(target)
        selected = target
        for (index, content) in [slots.session, slots.history, slots.calendar].enumerated() {
            // Selecting the tab already shown keeps its entrance; any other tab ends its motion.
            if changed || index != target.rawValue {
                content.view.layer?.removeAnimation(forKey: Motion.fadeKey); content.view.layer?.removeAnimation(forKey: Motion.revealKey)
            }
            if index != target.rawValue, !content.view.isHidden { Motion.settle(content.view) }
            content.view.isHidden = index != target.rawValue; buttons[index].selected = index == target.rawValue
            buttons[index].setAccessibilityValue(index == target.rawValue)
            if changed && index == target.rawValue { Motion.reveal(content.view, rise: 3) }
        }
        if changed { selection.move(to: buttons[target.rawValue].frame, animated: true) }
        needsLayout = true; needsDisplay = true
    }
    public func closeSound() {
        soundGeneration += 1; soundClosing = true; soundOverlay.closing = true
        let generation = soundGeneration
        transition(soundOverlay, to: 0, duration: 0.1)
        // Closing waits for the fade only when the fade animates (the shared motion policy also counts occlusion).
        // Reduce Motion and visibility come from the shared motion policy (`canAnimate`); the window check also
        // covers a window that is not on screen while the policy says visible (the shell checks' window).
        if window?.isVisible != true || !Motion.canAnimate(soundOverlay) { finishSoundDismissal(generation: generation) }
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
        // Reopening while the close fade runs continues from the drawn opacity; a fresh open grows out of the music button.
        let interrupted = soundOverlay.layer?.animation(forKey: Motion.fadeKey) != nil
        soundOverlay.isHidden = false
        layoutSubtreeIfNeeded()
        if interrupted { transition(soundOverlay, to: 1, duration: 0.14) }
        else {
            soundOverlay.alphaValue = 1
            // Grows out of Music; when a notice hides Music (opened from the notch or a shortcut), from the centre.
            let anchor = music.isHidden || bounds.width <= 0 || bounds.height <= 0 ? CGPoint(x: 0.5, y: 0.5)
                : CGPoint(x: music.frame.midX / bounds.width, y: music.frame.midY / bounds.height)
            Motion.reveal(soundOverlay, rise: 6, scale: 0.96, anchor: anchor, spring: .smooth)
        }
        needsLayout = true
        window?.makeFirstResponder(soundOverlay)
    }
    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard let host, host.appearance == .system else { return }
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if host.systemDark != dark { host.systemDark = dark }
    }
    /// The content's own shortcuts before the shell's (a selected calendar block takes ⌘D, ⌘C, ⌘V, ⌘E).
    public var keyFirst: (NSEvent) -> Bool = { _ in false }
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if keyFirst(event) { return true }
        if let host = host, host.handleKey(event, editingText: window?.firstResponder is NSTextView, protectsSession: host.shortcutsProtected()) { return true }
        return super.performKeyEquivalent(with: event)
    }
    public var modalContent: () -> NSView? = { nil }
    weak var host: ShellHost?
}

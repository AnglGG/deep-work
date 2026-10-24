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

    public var sessionOverlayPresented = false { didSet { needsLayout = true } }
    var selected: ShellDestination = .session
    var dark = false
    var deepTotal = 0, total = 0
    var buttons: [ShellButton] = []
    let mini = ShellButton("") {}
    let music = ShellButton("♪ Música      ⌄") {}
    let more = ShellButton("⋯") {}
    let undoButton = ShellButton("Deshacer") {}
    let notice = NSTextField(labelWithString: "")
    let soundPopover = NSPopover()
    public override var isFlipped: Bool { true }
    init(slots: ShellSlots) {
        self.slots = slots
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
        select(.session)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    func select(_ target: ShellDestination) {
        releaseHiddenFocus(target)
        selected = target
        for (index, content) in [slots.session, slots.history, slots.calendar].enumerated() {
            content.view.isHidden = index != target.rawValue; buttons[index].selected = index == target.rawValue
            buttons[index].setAccessibilityValue(index == target.rawValue)
        }
        needsLayout = true; needsDisplay = true
    }
    func showSound() {
        if soundPopover.isShown { soundPopover.performClose(nil); return }
        let controller = NSViewController(); controller.view = slots.sound.view
        soundPopover.contentViewController = controller
        soundPopover.behavior = .transient
        soundPopover.contentSize = NSSize(width: min(360, bounds.width - 48), height: min(400, bounds.height - 100))
        slots.sound.refresh()
        soundRequested()
        guard presentationsAllowed else { return }
        soundPopover.show(relativeTo: music.bounds, of: music, preferredEdge: .maxY)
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
    weak var host: ShellHost?
}

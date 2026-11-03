import AppKit

@MainActor public final class SoundPanel: NSView {
    let controller: UISoundController
    let paste: () -> String
    let importFiles: (@escaping ([URL]) -> Void) -> Void
    let content = SoundSurface()
    let viewport = NSScrollView()
    let pointer = SoundPointer()
    let footer = SoundButton()
    let expand = SoundButton()
    var choices: [NSButton] = []
    let editor = SoundPasteField()
    let editorLabel = NSTextField(labelWithString: "Biblioteca")
    let noise = SoundButton(), addToggle = SoundButton()
    let playbackState = NSTextField(labelWithString: "")
    let volumeValue = NSTextField(labelWithString: "")
    let volumeLabel = NSTextField(labelWithString: "Volumen")
    var adding = false
    var noiseKind = UISoundKind.brown
    let play = SoundButton()
    let add = SoundButton(), cancel = SoundButton()
    let scroll = NSScrollView()
    let rows = FlippedSoundView()
    var libraryRows: [String: YouTubeRow] = [:]
    let feedback = NSTextField(wrappingLabelWithString: "")
    let current = NSTextField(wrappingLabelWithString: "")
    let previous = SoundButton(), next = SoundButton(), retry = SoundButton(), undo = SoundButton()
    let shuffle = SoundSwitch(checkboxWithTitle: "Aleatorio", target: nil, action: nil)
    let keep = SoundSwitch(checkboxWithTitle: "Seguir sonando al pausar la sesión", target: nil, action: nil)
    let volume = SoundSlider(value: 20, minValue: 0, maxValue: 100, target: nil, action: nil)
    let tracks = NSPopUpButton(), importButton = SoundButton()
    let credit = NSTextField(wrappingLabelWithString: "")
    var isExpanded = true
    private var lastPresentation: SoundPresentation?
    public var reservesCompletionBand = false
    public var externallyHosted = false { didSet { needsLayout = true } }
    public var onDismiss: () -> Void = {}
    public init(controller: UISoundController, paste: @escaping () -> String = {
        NSPasteboard.general.string(forType: .string) ?? ""
    }, importFiles: @escaping (@escaping ([URL]) -> Void) -> Void = { $0([]) }) {
        self.controller = controller; self.paste = paste; self.importFiles = importFiles
        super.init(frame: .zero)
        configure()
        controller.onChange = { [weak self] in self?.refresh() }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("Use init(controller:)") }
    public func setExpanded(_ value: Bool) { isExpanded = value; needsLayout = true }
    public override func hitTest(_ point: NSPoint) -> NSView? {
        let result = super.hitTest(point)
        return result === self ? nil : result
    }
    public override func cancelOperation(_ sender: Any?) {
        if externallyHosted { onDismiss(); return }
        setExpanded(false); window?.makeFirstResponder(expand)
    }
    public override var isFlipped: Bool { true }
    public override func layout() { super.layout(); arrange() }
    public func refresh() {
        let presentation = SoundPresentation(snapshot: controller.snapshot, adding: adding,
            reservesCompletionBand: reservesCompletionBand)
        guard presentation != lastPresentation else { return }
        render(presentation.snapshot)
        lastPresentation = presentation
        needsLayout = true; needsDisplay = true
    }
    func perform(_ action: () throws -> Void) {
        do { try action() } catch { controller.report(error) }
    }
    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { if externallyHosted { onDismiss(); return }; isExpanded = false; needsLayout = true; window?.makeFirstResponder(expand) }
        else { super.keyDown(with: event) }
    }
}

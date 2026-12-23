import AppKit

/// The window's content: the organizer fills it; notices float at the bottom on the system's glass; always dark.
public final class ShellHostView: NSView {
    let content: NSView
    public var presentationsAllowed = false
    var undo: () -> Void = {}
    let undoButton = ToastButton("Deshacer")
    let notice = NSTextField(labelWithString: "")
    lazy var toast = ShellToast([notice, undoButton])
    public override var isFlipped: Bool { true }
    init(content: NSView) {
        self.content = content
        super.init(frame: NSRect(x: 0, y: 0, width: 560, height: 660))
        appearance = NSAppearance(named: .darkAqua)
        addSubview(content)
        undoButton.invoke = { [weak self] in self?.undo() }
        toast.isHidden = true; undoButton.isHidden = true; addSubview(toast)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    /// The content's own shortcuts before the shell's (a selected calendar block takes ⌘D, ⌘C, ⌘V, ⌘E).
    public var keyFirst: (NSEvent) -> Bool = { _ in false }
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if keyFirst(event) { return true }
        if let host = host, host.handleKey(event, editingText: window?.firstResponder is NSTextView, protectsSession: host.shortcutsProtected()) { return true }
        return super.performKeyEquivalent(with: event)
    }
    /// What has the keyboard when the window opens.
    public var firstFocus: () -> NSView? = { nil }
    /// How far up from the window's foot a notice reaches; 0 with none.
    public var onNotice: (CGFloat) -> Void = { _ in }
    var noticeTop: CGFloat = 0 { didSet { if noticeTop != oldValue { onNotice(noticeTop) } } }
    public var modalContent: () -> NSView? = { nil }
    weak var host: ShellHost?
}

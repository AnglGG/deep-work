import AppKit
import CaptureAdapter

/// One row of «Guardar también lo que tengo delante»: what it reads and, at the right, «Permitido», what is missing, or
/// the button that gives it. macOS asks only when that button is pressed.
@MainActor final class FrontPermitRow: NSView {
    let source: FrontSource
    let button = NSButton(title: "Permitir…", target: nil, action: nil)
    let state = NSTextField(labelWithString: "")
    private let name: NSTextField, detail: NSTextField
    private let permits: any FrontPermitting
    private(set) var permit: FrontPermit?
    private(set) var asking = false
    /// Accessibility does not say whether he refused: once asked, its place is Settings.
    private var asked = false
    static func height(_ source: FrontSource) -> CGFloat { source.detail.isEmpty ? 22 : 38 }

    init(_ source: FrontSource, permits: any FrontPermitting) {
        self.source = source; self.permits = permits
        name = NSTextField(labelWithString: source.name.prefix(1).uppercased() + source.name.dropFirst()); detail = NSTextField(labelWithString: source.detail)
        super.init(frame: .zero)
        name.font = .systemFont(ofSize: 12); name.lineBreakMode = .byTruncatingTail
        for label in [detail, state] { label.font = .systemFont(ofSize: 11); label.textColor = .secondaryLabelColor }
        state.alignment = .right
        button.bezelStyle = .rounded; button.controlSize = .small; button.target = self; button.action = #selector(pressed); button.isHidden = true
        for view in [name, detail, state, button] { addSubview(view) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }

    /// Asks macOS how it stands, never Ángel.
    func refresh() async {
        guard !asking else { return }
        show(await permits.state(of: source.id))
    }
    private func show(_ new: FrontPermit) {
        permit = new == .askable && asked ? .refused : new
        switch permit {
        case .allowed: state.stringValue = "Permitido"
        case .closed: state.stringValue = "Abre \(source.name) y vuelve"
        default: state.stringValue = ""
        }
        button.title = permit == .refused ? "Abrir Ajustes del Sistema" : "Permitir…"
        button.setAccessibilityLabel(button.title + " para " + source.name)
        button.isHidden = ![.askable, .refused].contains(permit)
        needsLayout = true
    }
    @objc private func pressed() {
        guard !asking else { return }
        if permit == .refused { permits.openSettings(for: source.id); return }
        asking = true; button.isHidden = true; state.stringValue = "Contesta al aviso de macOS"; needsLayout = true
        Task { [weak self, permits, source] in
            await permits.ask(for: source.id)
            guard let self else { return }
            asking = false; asked = asked || source.id == FrontSource.accessibility
            await refresh()
        }
    }
    override func layout() {
        super.layout()
        button.sizeToFit()
        let right = button.isHidden ? min(bounds.width * 0.6, ceil(state.intrinsicContentSize.width) + 4) : button.frame.width
        button.frame = NSRect(x: bounds.width - right, y: 0, width: right, height: button.frame.height)
        state.frame = NSRect(x: bounds.width - right, y: 3, width: right, height: 15)
        name.frame = NSRect(x: 0, y: 2, width: bounds.width - right - 8, height: 17)
        detail.frame = NSRect(x: 0, y: 20, width: bounds.width, height: 15)
    }
}

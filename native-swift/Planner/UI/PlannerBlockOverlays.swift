import AppKit

/// BloqueGestos 6: «Mover «Reunión CutMax»» with Solo este / Este y los siguientes / Todos over a scrim. The button
/// names what happens (Mover, Guardar, Eliminar); Cancelar or esc leaves the series as it was.
final class PlannerScopeDialog: NSView {
    let heading: String
    var scope: PlannerScope = .this { didSet { refresh() } }
    var onChoose: (PlannerScope) -> Void = { _ in }, onCancel: () -> Void = {}
    lazy var radios = PlannerScope.allCases.map { scope in BlockButton(scope.title, style: .radio(false)) { [weak self] in self?.scope = scope } }
    lazy var cancel = BlockButton("Cancelar", style: .bordered) { [weak self] in self?.onCancel() }
    let confirm: BlockButton
    static let width: CGFloat = 299, height: CGFloat = 160
    override var isFlipped: Bool { true }
    init(verb: String, title: String) {
        heading = "\(verb) «\(title)»"
        confirm = BlockButton(verb, style: .primary)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.height))
        confirm.handler = { [weak self] in guard let self else { return }; self.onChoose(self.scope) }
        for view in radios + [cancel, confirm] { addSubview(view) }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(heading); setAccessibilitySubrole(.dialog)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    func refresh() { for (index, radio) in radios.enumerated() { radio.style = .radio(PlannerScope.allCases[index] == scope) } }
    override func layout() {
        super.layout()
        for (index, radio) in radios.enumerated() { radio.frame = NSRect(x: 18, y: 44 + CGFloat(index) * 23, width: radio.fittingWidth, height: 20) }
        confirm.frame = NSRect(x: bounds.width - 18 - 66, y: 116, width: 66, height: 27)
        cancel.frame = NSRect(x: confirm.frame.minX - 9 - 79, y: 116, width: 79, height: 27)
    }
    override func draw(_ dirtyRect: NSRect) {
        Theme.drawPopover(NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12))
        let font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        BlockText.draw(PlannerText.ellipsized(heading, width: bounds.width - 36, font: font), at: NSPoint(x: 18, y: 16), font: font, color: Theme.text)
    }
}

/// BloqueGestos 5: «"PR de marketing-hub" eliminado · Deshacer ⌘Z», dark, at the bottom of the calendar for 8 s.
final class PlannerToast: NSView {
    let message: String
    var onUndo: () -> Void = {}
    lazy var undo = BlockButton("", style: .link, label: "Deshacer (⌘Z)") { [weak self] in self?.onUndo() }
    static let font = NSFont.systemFont(ofSize: 12), bold = NSFont.systemFont(ofSize: 12, weight: .semibold)
    override var isFlipped: Bool { true }
    init(_ message: String) {
        self.message = message
        super.init(frame: .zero)
        addSubview(undo)
        setAccessibilityElement(true); setAccessibilityRole(.staticText); setAccessibilityLabel(message)
    }
    required init?(coder: NSCoder) { fatalError() }
    var fittingWidth: CGFloat { 14 + PlannerText.width(message, Self.font) + 40 + PlannerText.width("Deshacer", Self.bold) + 14 + PlannerText.width("⌘Z", Self.font) + 14 }
    override func layout() {
        super.layout()
        let keys = PlannerText.width("⌘Z", Self.font), width = PlannerText.width("Deshacer", Self.bold)
        undo.frame = NSRect(x: bounds.width - 14 - keys - 14 - width, y: (bounds.height - 18) / 2, width: width, height: 18)
    }
    override func draw(_ dirtyRect: NSRect) {
        Theme.drawPopover(NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8), fill: Theme.toastBackground, blur: 16, offset: 4)
        let room = undo.frame.minX - 14 - 24
        PlannerText.draw(PlannerText.ellipsized(message, width: room, font: Self.font), x: 14, top: 0, height: bounds.height, font: Self.font, color: Theme.toastText)
        let link = undo.frame
        PlannerText.draw("Deshacer", x: link.minX, top: 0, height: bounds.height, font: Self.bold, color: Theme.toastText)
        Theme.toastText.setFill(); NSRect(x: link.minX, y: bounds.midY + 8, width: link.width, height: 1).fill()
        PlannerText.draw("⌘Z", x: bounds.width - 14 - PlannerText.width("⌘Z", Self.font), top: 0, height: bounds.height, font: Self.font, color: Theme.toastText.withAlphaComponent(0.55))
    }
}

import AppKit

@MainActor final class YouTubeRow: NSView, NSTextFieldDelegate {
    let id: String
    let controller: UISoundController
    let select = SoundButton(), actions = SoundButton()
    let subtitle = NSTextField(labelWithString: "")
    let rename = SoundButton(), remove = SoundButton()
    let edit = NSTextField()
    var editing = false, expanded = false, active = false
    var tagIndex = 0
    init(id: String, controller: UISoundController) {
        self.id = id; self.controller = controller
        super.init(frame: .zero)
        identifier = .init(id)
        for (button, title, selector) in [(select, "", #selector(selectSource)), (actions, "Más", #selector(showActions)),
            (rename, "Renombrar", #selector(beginRename)), (remove, "Eliminar", #selector(deleteSource))] {
            button.title = title; button.font = .systemFont(ofSize: 11); button.target = self
            button.plain = true
            button.action = selector; button.bezelStyle = .inline; addSubview(button)
        }
        select.alignment = .left; select.lineBreakMode = .byTruncatingTail
        actions.setAccessibilityLabel("Acciones del elemento")
        subtitle.font = .systemFont(ofSize: 10); subtitle.textColor = .secondaryLabelColor; addSubview(subtitle)
        edit.usesSingleLineMode = true; edit.cell?.wraps = false; edit.cell?.isScrollable = true
        edit.lineBreakMode = .byClipping
        edit.setAccessibilityLabel("Nombre del elemento")
        edit.delegate = self; edit.font = .systemFont(ofSize: 12); addSubview(edit)
        rename.isHidden = true; remove.isHidden = true; edit.isHidden = true
    }
    required init?(coder: NSCoder) { fatalError("Use init(id:controller:)") }
    override var isFlipped: Bool { true }
    func update(title: String, subtitle text: String, active: Bool) {
        select.title = title; select.toolTip = title; subtitle.stringValue = text; self.active = active
        select.font = .systemFont(ofSize: 12, weight: active ? .semibold : .regular)
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        select.frame = NSRect(x: 6, y: 3, width: bounds.width - 40, height: 22)
        subtitle.frame = NSRect(x: 8, y: 27, width: bounds.width - 40, height: 14)
        actions.frame = NSRect(x: bounds.width - 32, y: 10, width: 32, height: 28)
        rename.frame = NSRect(x: 4, y: 23, width: 90, height: 24)
        remove.frame = NSRect(x: 100, y: 23, width: 80, height: 24)
        edit.frame = NSRect(x: 4, y: 8, width: bounds.width - 8, height: 28)
    }
    override func draw(_ dirtyRect: NSRect) {
        if active { NSColor.windowBackgroundColor.setFill(); NSBezierPath(roundedRect: NSRect(x: 1, y: 3, width: bounds.width - 36, height: bounds.height - 8), xRadius: 8, yRadius: 8).fill(); NSColor.labelColor.setFill(); NSRect(x: 0, y: 4, width: 1, height: bounds.height - 9).fill() }
        NSColor.separatorColor.setFill(); NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }
    func perform(_ action: () throws -> Void) {
        do { try action() } catch { controller.report(error) }
    }
    @objc func selectSource() { perform { try controller.selectSource(id) } }
    @objc func showActions() {
        expanded.toggle(); rename.isHidden = !expanded; remove.isHidden = !expanded; subtitle.isHidden = expanded
    }
    @objc func beginRename() {
        subtitle.isHidden = true
        editing = true; edit.stringValue = select.title; edit.isHidden = false
        select.isHidden = true; actions.isHidden = true; rename.isHidden = true; remove.isHidden = true
        window?.makeFirstResponder(edit); edit.selectText(nil)
        if let editor = edit.currentEditor() as? NSTextView {
            editor.isHorizontallyResizable = true; editor.textContainer?.widthTracksTextView = false
            editor.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: 24)
        }
    }
    @objc func deleteSource() { perform { try controller.remove(id) } }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) { finishRename(); return true }
        guard commandSelector == #selector(NSResponder.insertNewline(_:)) else { return false }
        do { try controller.rename(id, title: edit.stringValue); finishRename() }
        catch { controller.report(error) }
        return true
    }
    func finishRename() {
        editing = false; expanded = false; edit.isHidden = true; select.isHidden = false; actions.isHidden = false
        subtitle.isHidden = false; window?.makeFirstResponder(select)
    }
}

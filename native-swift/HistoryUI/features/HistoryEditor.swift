import AppKit

final class HistoryEditor: NSView {
    let objective = NSTextField()
    let note = NSTextField()
    let minutes = NSTextField()
    let kind = NSPopUpButton(frame: .zero, pullsDown: false)
    let error = NSTextField(labelWithString: "")
    let record: HistoryRecord
    override var isFlipped: Bool { true }
    init(record: HistoryRecord, dark: Bool, save: @escaping () -> Void, cancel: @escaping () -> Void) {
        self.record = record; super.init(frame: .zero)
        objective.stringValue = record.objective; note.stringValue = record.result ?? ""
        minutes.stringValue = String(record.elapsedMs / 60000)
        minutes.isEnabled = record.segments == nil
        kind.addItems(withTitles: ["Profundo", "Superficial"]); kind.selectItem(at: record.kind == "shallow" ? 1 : 0)
        let fields: [(String, NSControl)] = [("Objetivo", objective), ("Nota", note), ("Minutos efectivos", minutes), ("Tipo", kind)]
        for (index, pair) in fields.enumerated() {
            let y = CGFloat(index) * 64
            let label = HistoryStyle.label(pair.0, dark: dark); label.frame = NSRect(x: 0, y: y, width: 200, height: 18); addSubview(label)
            pair.1.frame = NSRect(x: 0, y: y + 24, width: 290, height: 28)
            pair.1.identifier = NSUserInterfaceItemIdentifier("editor-" + ["objective", "note", "minutes", "kind"][index])
            pair.1.setAccessibilityLabel(pair.0); addSubview(pair.1)
        }
        let saving = HistoryButton("Guardar", id: "editor-save", action: save)
        saving.dark = dark; saving.keyEquivalent = "\r"; saving.frame = NSRect(x: 0, y: 270, width: 90, height: 32); addSubview(saving)
        let cancelling = HistoryButton("Cancelar", id: "editor-cancel", action: cancel)
        cancelling.dark = dark; cancelling.keyEquivalent = "\u{1b}"; cancelling.frame = NSRect(x: 100, y: 270, width: 90, height: 32); addSubview(cancelling)
        error.frame = NSRect(x: 0, y: 314, width: 290, height: 48); error.maximumNumberOfLines = 3
        error.font = .systemFont(ofSize: 11); error.textColor = HistoryStyle.muted(dark); addSubview(error)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    override func layout() {
        for view in subviews where view is NSTextField || view is NSPopUpButton {
            view.frame.size.width = bounds.width
        }
    }
}

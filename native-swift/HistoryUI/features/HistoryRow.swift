import AppKit

final class HistoryRow: NSView {
    let record: HistoryRecord
    let dark: Bool
    let expanded: Bool
    let timeZone = TimeZone.current
    let kind: (String) -> Void
    let kindMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    var titleHeight: CGFloat = 20
    var noteHeight: CGFloat = 0
    var noteText: String? { record.result?.isEmpty == false ? record.result : record.reviewDraft }
    var hasDetails: Bool { true }
    var rowHeight: CGFloat { 70 + titleHeight - 20 + (expanded ? 64 + noteHeight : 0) }
    func prepare(width: CGFloat) -> CGFloat {
        let title = subviews.first { $0.identifier?.rawValue == "title" } as! NSTextField
        titleHeight = min(38, max(20, ceil((title.stringValue as NSString).boundingRect(with: NSSize(width: max(1, width - 100), height: 1000),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: NSFont.systemFont(ofSize: 13)]).height)))
        if expanded, let note = subviews.first(where: { $0.identifier?.rawValue == "note" }) as? NSTextField {
            noteHeight = max(18, ceil((note.stringValue as NSString).boundingRect(with: NSSize(width: max(1, width), height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: NSFont.systemFont(ofSize: 11)]).height)) + 6
        }
        return rowHeight
    }
    override var isFlipped: Bool { true }
    init(record: HistoryRecord, dark: Bool, expanded: Bool, edit: @escaping () -> Void,
         delete: @escaping () -> Void, kind: @escaping (String) -> Void, details: @escaping () -> Void) {
        self.record = record; self.dark = dark; self.expanded = expanded; self.kind = kind
        super.init(frame: .zero)
        let title = HistoryStyle.label(record.objective.isEmpty ? (record.kind == "shallow" ? "Superficial" : "Profundo") : record.objective,
                                       size: 13, dark: dark, muted: false)
        title.toolTip = record.objective
        title.maximumNumberOfLines = 0; title.lineBreakMode = .byWordWrapping
        title.cell?.wraps = true; title.cell?.isScrollable = false
        title.identifier = NSUserInterfaceItemIdentifier("title"); addSubview(title)
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es"); formatter.dateFormat = "d MMM"
        let date = HistoryDate.parse(record.endedAt).map(formatter.string) ?? ""
        let meta = HistoryStyle.label(date + " · " + (record.kind == "shallow" ? "Superficial":"Profundo") + (record.source == "manual" ? " · Manual":""), dark: dark); meta.identifier = NSUserInterfaceItemIdentifier("date"); addSubview(meta)
        kindMenu.addItems(withTitles: ["Profundo", "Superficial"]); kindMenu.selectItem(at: record.kind == "shallow" ? 1 : 0)
        kindMenu.target = self; kindMenu.action = #selector(changeKind); kindMenu.font = .systemFont(ofSize: 11)
        kindMenu.identifier = NSUserInterfaceItemIdentifier("kind-" + record.id)
        kindMenu.setAccessibilityLabel("Tipo de trabajo: " + (record.objective.isEmpty ? "Sin objetivo" : record.objective)); addSubview(kindMenu); kindMenu.isHidden = !expanded
        let time = HistoryStyle.label(HistoryStyle.duration(record.elapsedMs), size: 13, dark: dark, muted: false)
        time.identifier = NSUserInterfaceItemIdentifier("time"); time.alignment = .right; addSubview(time)
        let remove = HistoryButton("Eliminar", id: "delete-" + record.id, action: delete); remove.dark = dark; remove.isHidden = !expanded; addSubview(remove)
        let editing = HistoryButton("Editar", id: "edit-" + record.id, action: edit); editing.dark = dark; editing.isHidden = !expanded; addSubview(editing)
        if hasDetails {
            let disclosure = HistoryButton(expanded ? "Cerrar detalle":"Detalles", id: "details-" + record.id, action: details)
            disclosure.dark = dark; addSubview(disclosure)
        }
        if expanded {
            let quality = [1: "Dispersa", 2: "A ratos", 3: "Profunda"][record.quality ?? 0]
            let note = HistoryStyle.label([noteText, quality.map { "Valoración anterior: " + $0 }].compactMap { $0 }.joined(separator: "\n"), dark: dark)
            note.maximumNumberOfLines = 0; note.lineBreakMode = .byWordWrapping; note.cell?.wraps = true; note.cell?.isScrollable = false; note.identifier = NSUserInterfaceItemIdentifier("note"); addSubview(note)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    @objc func changeKind() { kind(kindMenu.indexOfSelectedItem == 1 ? "shallow" : "deep") }
    override func layout() {
        for view in subviews {
            let id = view.identifier?.rawValue ?? ""
            let extra = titleHeight - 20
            if id == "title" { view.frame = NSRect(x: 0, y: 13, width: max(0, bounds.width - 100), height: titleHeight) }
            else if id == "date" { view.frame = NSRect(x: 0, y: 36 + extra, width: max(0, bounds.width - 84), height: 16) }
            else if id.hasPrefix("kind-") { view.frame = NSRect(x: 0, y: 64 + extra, width: 112, height: 24) }
            else if id == "time" { view.frame = NSRect(x: bounds.width - 100, y: 13, width: 100, height: 20) }
            else if id.hasPrefix("delete-") { view.frame = NSRect(x: 0, y: 92 + extra + noteHeight, width: 52, height: 28) }
            else if id.hasPrefix("edit-") { view.frame = NSRect(x: 60, y: 92 + extra + noteHeight, width: 44, height: 28) }
            else if id.hasPrefix("details-") { view.frame = NSRect(x: bounds.width-84, y: 32 + extra, width: 84, height: 28) }
            else if id == "note" { view.frame = NSRect(x: 0, y: 90 + extra, width: bounds.width, height: noteHeight) }
        }
    }
}
enum HistoryDate {
    static func parse(_ stamp: String?) -> Date? {
        guard let stamp else { return nil }
        let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: stamp) ?? ISO8601DateFormatter().date(from: stamp)
    }
}

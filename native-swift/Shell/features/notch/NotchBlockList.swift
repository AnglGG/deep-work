import AppKit

/// Bloque's checklist: one 26 pt row per task, its circle (a `NotchCheck`, the button) and its title (drawn). It lives in a
/// scroll view so the unfolded list («y N más») stays inside the panel's cap: folded it shows at most
/// `ShellNotchFeed.blockTaskLimit` rows and never scrolls; unfolded it scrolls, an opaque band with a hairline marks the
/// edge with more rows past it (`NotchListFade`), and a circle that takes keyboard focus scrolls its row into view. A
/// scrolling list keeps a `fade`-tall band inside each end and a viewport of whole rows between them, and rests on whole
/// rows after a scroll: the band then hides the sliver of the row past the edge, never a row that is meant to be read.
/// Two rows with the same title show their details after it, muted (`NotchBlockRows.suffixes`). A refused row is taller
/// by its refusal's own line under the title (`NotchRefusalLine`); scrolling then rests on each row's top.
final class NotchBlockList: NSScrollView {
    static let fade: CGFloat = 10
    let rows = NotchBlockRows()
    private let topFade = NotchListFade(top: true), bottomFade = NotchListFade(top: false)
    private var boundsToken: NSObjectProtocol?, scrollEndToken: NSObjectProtocol?
    /// The band reserved at each end: `fade` while the list scrolls, 0 when it fits.
    private(set) var inset: CGFloat = 0
    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsBackground = false; borderType = .noBorder
        hasVerticalScroller = true; hasHorizontalScroller = false; autohidesScrollers = true
        scrollerStyle = .overlay; scrollerKnobStyle = .light
        horizontalScrollElasticity = .none; verticalScrollElasticity = .allowed
        contentView.drawsBackground = false; contentView.postsBoundsChangedNotifications = true
        documentView = rows
        addSubview(topFade); addSubview(bottomFade)
        boundsToken = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: contentView, queue: .main) { [weak self] _ in
            self?.updateFades()
        }
        scrollEndToken = NotificationCenter.default.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: self, queue: .main) { [weak self] _ in
            self?.restOnRow()
        }
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    deinit { [boundsToken, scrollEndToken].compactMap { $0 }.forEach { NotificationCenter.default.removeObserver($0) } }
    /// The rows' height (and the bands at each end) and the viewport; a list that fits scrolls back to its top.
    func update(contentHeight: CGFloat, inset: CGFloat = 0) {
        self.inset = inset; rows.inset = inset
        let size = NSSize(width: contentSize.width, height: contentHeight + 2 * inset)
        if rows.frame.size != size { rows.frame.size = size }
        if contentHeight <= contentSize.height + 0.5, contentView.bounds.origin.y != 0 { scrollToTop() }
        rows.needsDisplay = true; updateFades()
    }
    func scrollToTop() { contentView.scroll(to: .zero); reflectScrolledClipView(contentView); updateFades() }
    private var row: CGFloat { ShellNotchView.blockTaskRow }
    private var maxOffset: CGFloat { max(0, rows.frame.height - contentView.bounds.height) }
    /// Whole rows between the bands.
    var visibleRows: Int { max(1, Int(((contentView.bounds.height - 2 * inset) / row).rounded(.down))) }
    /// Offsets a scroll rests on: each row's top under the top band.
    var restOffsets: [CGFloat] { (0..<rows.rowCount).map { rows.rowTop($0) - inset } }
    /// Brings the row holding `rect` (rows' coordinates) fully between the fades, resting on a row's top.
    func reveal(_ rect: NSRect) {
        guard maxOffset > 0 else { return }
        let index = rows.rowIndex(at: rect.midY)
        let top = rows.rowTop(index), bottom = top + rows.rowHeight(index), visible = contentView.bounds
        // Fully between the bands already: nothing moves.
        if top < visible.minY + inset - 0.5 { scroll(toOffset: min(maxOffset, max(0, top - inset)), animated: false) }
        else if bottom > visible.maxY - inset + 0.5 {
            let needed = bottom + inset - visible.height
            scroll(toOffset: min(maxOffset, restOffsets.filter { $0 >= needed - 0.5 }.min() ?? needed), animated: false)
        }
    }
    /// After a trackpad or wheel scroll the list settles on the nearest row's top (or its end).
    func restOnRow(animated: Bool = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        guard maxOffset > 0 else { return }
        let offset = contentView.bounds.minY
        let candidates = restOffsets.filter { $0 >= 0 && $0 <= maxOffset + 0.5 } + [maxOffset]
        guard let nearest = candidates.min(by: { abs($0 - offset) < abs($1 - offset) }) else { return }
        scroll(toOffset: min(maxOffset, nearest), animated: animated)
    }
    private func scroll(toOffset y: CGFloat, animated: Bool) {
        guard abs(contentView.bounds.minY - y) > 0.5 else { return }
        guard animated else { contentView.scroll(to: NSPoint(x: 0, y: y)); reflectScrolledClipView(contentView); updateFades(); return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: y))
        }, completionHandler: { [weak self] in
            guard let self else { return }
            reflectScrolledClipView(contentView); updateFades()
        })
    }
    /// Rows above or below the viewport: a `fade`-tall fade to black on that edge, over the band kept for it.
    var scrollable: (up: Bool, down: Bool) {
        let visible = contentView.bounds
        return (visible.minY > 0.5, visible.maxY < rows.frame.height - 0.5)
    }
    override func tile() {
        super.tile()
        // NSScrollView reports itself flipped: its top edge is at minY then (placing the top band at maxY put it at the
        // bottom and left the real top edge bare, round 5).
        let top = isFlipped ? 0 : bounds.height - Self.fade, bottom = isFlipped ? bounds.height - Self.fade : 0
        topFade.frame = NSRect(x: 0, y: top, width: bounds.width, height: Self.fade)
        bottomFade.frame = NSRect(x: 0, y: bottom, width: bounds.width, height: Self.fade)
        updateFades()
    }
    private func updateFades() {
        let (up, down) = scrollable
        if topFade.isHidden == up { topFade.isHidden = !up }
        if bottomFade.isHidden == down { bottomFade.isHidden = !down }
    }
}

extension NotchBlockRows.Entry {
    /// The row has its second line: a refusal or «pendiente de sincronizar».
    var hasLine: Bool { error != nil || queued }
}

/// The checklist's rows: the titles are drawn here, the circles are subviews (`ShellNotchView.blockChecks`).
final class NotchBlockRows: NSView {
    /// `error`: the origin refused the last change of the task (or never answered); drawn on its own line under the title.
    /// `saving`: its press waits for the answer («guardando…» after the title, muted). `queued`: its last answer was queued
    /// («pendiente de sincronizar» on the refusal's line, muted).
    /// `switchable`: a pending row other than the active one, which a click on its title switches the block to
    /// (`switchTo`); `keyFocus`: its circle has keyboard focus. A switchable row under the pointer or with keyboard focus is
    /// highlighted: a faint wash and the switch symbol at its right end (the title gives way to it).
    struct Entry: Equatable {
        var task: ShellNotchTask; var focus: Bool; var error: String? = nil; var saving = false; var queued = false
        var switchable = false; var keyFocus = false
    }
    var entries: [Entry] = [] {
        didSet {
            guard oldValue != entries else { return }
            suffixes = Self.suffixes(entries); needsDisplay = true
            if let hoveredID, !entries.contains(where: { $0.task.id == hoveredID && $0.switchable }) { self.hoveredID = nil }
            window?.invalidateCursorRects(for: self)
        }
    }
    /// A click on a switchable row's title: the block works on that task (`ShellNotchView.switchBlockTask`); true when it did.
    var switchTo: ((String) -> Bool)?
    /// «Cambiar a esta tarea» (or «Reanudar y cambiar»): the highlighted row's tooltip.
    var switchTitle: String?
    /// The switchable row under the pointer.
    private(set) var hoveredID: String? {
        didSet {
            guard oldValue != hoveredID else { return }
            needsDisplay = true
            toolTip = hoveredID == nil ? nil : switchTitle
        }
    }
    private var hoverArea: NSTrackingArea?
    /// Tasks the feed left out, counted on a last line «+N más en Deep Work» of the unfolded list (0: no line).
    var overflow = 0 { didSet { if oldValue != overflow { needsDisplay = true } } }
    /// The band above the first row kept for the scrolling list's fade (`NotchBlockList.inset`).
    var inset: CGFloat = 0 { didSet { if oldValue != inset { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    static let titleLeft: CGFloat = 30
    /// Rows drawn: one per entry and the «+N más» line when it shows.
    var rowCount: Int { entries.count + (overflow > 0 ? 1 : 0) }
    /// A row's height: 26 pt, and the second line under the title while the task has a refusal or a queued answer.
    func rowHeight(_ index: Int) -> CGFloat {
        ShellNotchView.blockTaskRow + (index < entries.count && entries[index].hasLine ? NotchRefusalLine.height : 0)
    }
    /// Top of row `index` (`entries.count` is the «+N más» line), under the band kept for the fade.
    func rowTop(_ index: Int) -> CGFloat { inset + (0..<min(index, entries.count)).reduce(0) { $0 + rowHeight($1) } }
    /// The row holding `y` (rows' coordinates); the first above it, the last below.
    func rowIndex(at y: CGFloat) -> Int {
        let count = max(1, rowCount)
        return (0..<count).last { rowTop($0) <= y } ?? 0
    }
    func titleRect(_ index: Int) -> NSRect {
        NSRect(x: Self.titleLeft, y: rowTop(index) + 4, width: bounds.width - Self.titleLeft - 8, height: 18)
    }
    /// The row is highlighted: switchable and under the pointer or with keyboard focus.
    func highlighted(_ index: Int) -> Bool {
        guard index < entries.count, entries[index].switchable else { return false }
        return entries[index].keyFocus || entries[index].task.id == hoveredID
    }
    /// Room the switch symbol takes at a highlighted row's right end.
    static let switchRoom: CGFloat = 24
    /// The switch symbol of a highlighted row, at its right end on the title's line.
    func switchRect(_ index: Int) -> NSRect { NSRect(x: bounds.width - 8 - 14, y: rowTop(index) + 6, width: 14, height: 14) }
    /// The task row holding `point` (rows' coordinates), nil over the «+N más» line or past the rows.
    func entryIndex(at point: NSPoint) -> Int? {
        (0..<entries.count).first { point.y >= rowTop($0) && point.y < rowTop($0) + rowHeight($0) }
    }
    /// The switchable task whose title area (right of the circle) holds `point`.
    func switchableID(at point: NSPoint) -> String? {
        guard point.x >= Self.titleLeft - 4, point.x <= bounds.width, let index = entryIndex(at: point), entries[index].switchable else { return nil }
        return entries[index].task.id
    }
    // A click on a pending row's title switches the block to it; elsewhere the click goes on as before. The notch's panel
    // never becomes key from a click, so the first click acts.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let id = switchableID(at: point), switchTo?(id) == true { return }
        super.mouseDown(with: event)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area); hoverArea = area
    }
    override func mouseMoved(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseEntered(with event: NSEvent) { hover(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hoveredID = nil }
    /// The switchable row under `point` (rows' coordinates) is highlighted.
    func hover(at point: NSPoint) { hoveredID = switchableID(at: point) }
    override func resetCursorRects() {
        for index in entries.indices where entries[index].switchable {
            addCursorRect(NSRect(x: Self.titleLeft - 4, y: rowTop(index), width: bounds.width - Self.titleLeft + 4, height: rowHeight(index)), cursor: .pointingHand)
        }
    }
    var overflowRect: NSRect { titleRect(entries.count) }
    /// The key two titles share when they read the same: case and spacing aside.
    static func sameTitleKey(_ title: String) -> String {
        title.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }
    /// The muted suffix of each row whose title another row of the list shares («Budgy · Todoist»): what tells two «Revisar
    /// el copy» apart besides their circles' colour. Nil for a title of its own or a task without details.
    private(set) var suffixes: [String?] = []
    static func suffixes(_ entries: [Entry]) -> [String?] {
        var counts: [String: Int] = [:]
        for entry in entries { counts[Self.sameTitleKey(entry.task.title), default: 0] += 1 }
        return entries.map { entry in
            let detail = entry.task.detail.trimmingCharacters(in: .whitespaces)
            return (counts[Self.sameTitleKey(entry.task.title)] ?? 0) > 1 && !detail.isEmpty ? detail : nil
        }
    }
    /// What a row draws, in the rows' coordinates: the title and the suffix after it on the first line, each fitted (with
    /// «…») to the room it gets, and the refusal on its own line under them, the row's whole width.
    struct Layout: Equatable {
        var title: String, titleRect: NSRect
        var suffix: String?, suffixRect: NSRect
        var error: String?, errorRect: NSRect
        /// «pendiente de sincronizar» drawn in `errorRect` (no refusal).
        var queued = false
    }
    static let suffixSize: CGFloat = 12
    func layout(_ index: Int) -> Layout {
        let entry = entries[index]
        var title = titleRect(index)
        // A highlighted row keeps its right end for the switch symbol.
        if highlighted(index) { title.size.width -= Self.switchRoom }
        var error: String?, errorRect = NSRect.zero
        if entry.hasLine {
            // Its own line under the title, as wide as the row: the title keeps its line whole.
            errorRect = NSRect(x: Self.titleLeft, y: title.maxY + 2, width: bounds.width - Self.titleLeft - 8, height: 16)
            error = entry.error.map { NotchRefusalLine.text($0, width: errorRect.width) }
        }
        var suffix: String?, suffixRect = NSRect.zero
        // A shared title's details and, while its press waits, «guardando…».
        let shared = index < suffixes.count ? suffixes[index] : nil
        let note = entry.saving ? (shared.map { $0 + " · " } ?? "") + NotchTasksView.savingText : shared
        if let detail = note {
            let weight: NSFont.Weight = entry.focus ? .semibold : .medium
            let titleWidth = NotchText.width(entry.task.title, size: 13, weight: weight) + 2
            let detailWidth = NotchText.width(detail, size: Self.suffixSize, weight: .regular) + 2
            // The suffix keeps its width up to half the room; the title takes what is left and is cut first.
            let room = max(0, title.width - 8)
            let suffixWidth = min(detailWidth, room - min(titleWidth, room / 2))
            let titleRoom = min(titleWidth, room - suffixWidth)
            suffix = NotchText.fitted(detail, width: suffixWidth - 2, size: Self.suffixSize, weight: .regular)
            suffixRect = NSRect(x: title.minX + titleRoom + 8, y: title.minY + 1, width: suffixWidth, height: 16)
            title.size.width = titleRoom
        }
        return Layout(title: entry.task.title, titleRect: title, suffix: suffix, suffixRect: suffixRect, error: error, errorRect: errorRect,
                      queued: entry.error == nil && entry.queued)
    }
    override func draw(_ dirtyRect: NSRect) {
        // The task in focus semibold, a done one struck through; a shared title followed by its details, muted.
        for (index, entry) in entries.enumerated() {
            let row = layout(index)
            if highlighted(index) {
                // The faint wash of Tareas' highlighted row, and the switch symbol at the right end.
                Theme.white.withAlphaComponent(0.06).setFill()
                NSBezierPath(roundedRect: NSRect(x: 0, y: rowTop(index) + 1, width: bounds.width, height: rowHeight(index) - 2), xRadius: 7, yRadius: 7).fill()
                NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: nil)?
                    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold).applying(.init(paletteColors: [Theme.white.withAlphaComponent(0.7)])))?
                    .draw(in: switchRect(index), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            if let reason = entry.error { NotchRefusalLine.draw(reason, in: row.errorRect) }
            else if row.queued { NotchQueuedLine.draw(in: row.errorRect) }
            NotchText.draw(row.title, in: row.titleRect, size: 13, weight: entry.focus ? .semibold : .medium,
                           alpha: entry.task.done ? 0.5 : 1, color: Theme.white, strike: entry.task.done)
            if let suffix = row.suffix {
                NotchText.draw(suffix, in: row.suffixRect, size: Self.suffixSize, weight: .regular,
                               alpha: entry.task.done && !entry.saving ? NotchTasksView.doneDetailAlpha : 0.6, color: Theme.white)
            }
        }
        if overflow > 0 {
            NotchText.draw("+\(overflow) más en Deep Work", in: overflowRect.offsetBy(dx: 0, dy: 1), size: 12, weight: .regular, alpha: 0.6, color: Theme.white)
        }
    }
}

/// The end of a scrolled list with rows past it: an opaque band in the notch's black, so nothing of a row cut by the edge
/// shows (nor reads as drawn under the tabs), and a hairline on its inner edge that says «more this way».
final class NotchListFade: NSView {
    let top: Bool
    static let hairline: CGFloat = 1, hairlineAlpha: CGFloat = 0.16
    init(top: Bool) { self.top = top; super.init(frame: .zero); isHidden = true }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override var isOpaque: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill(); bounds.fill()
        // Not flipped: the top band's inner edge is its bottom.
        Theme.white.withAlphaComponent(Self.hairlineAlpha).setFill()
        NSRect(x: 0, y: top ? 0 : bounds.height - Self.hairline, width: bounds.width, height: Self.hairline).fill()
    }
}

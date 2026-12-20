import AppKit

/// Bloque's checklist: one 26 pt row per task, its circle (a `NotchCheck`, the button) and its title (drawn). It lives in a
/// scroll view so the unfolded list («y N más») stays inside the panel's cap: folded it shows at most
/// `ShellNotchFeed.blockTaskLimit` rows and never scrolls; unfolded it scrolls, an opaque band with a hairline marks the
/// edge with more rows past it (`NotchListFade`), and a circle that takes keyboard focus scrolls its row into view. A
/// scrolling list keeps a `fade`-tall band inside each end and a viewport of whole rows between them, and rests on whole
/// rows after a scroll: the band then hides the sliver of the row past the edge, never a row that is meant to be read.
/// Two rows with the same title show their details after it, muted (`NotchBlockRows.suffixes`).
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
    /// Brings the row holding `rect` (rows' coordinates) fully between the fades, moving by whole rows.
    func reveal(_ rect: NSRect) {
        guard maxOffset > 0 else { return }
        let index = max(0, Int(((rect.midY - inset) / row).rounded(.down)))
        // Fully between the bands now: from the first row whose top is under the top band to the last whose bottom is above
        // the bottom one.
        let first = Int((contentView.bounds.minY / row).rounded(.up)), last = Int((contentView.bounds.minY / row).rounded(.down)) + visibleRows - 1
        var top = Int((contentView.bounds.minY / row).rounded())
        if index < first { top = index } else if index > last { top = index - visibleRows + 1 } else { return }
        scroll(toOffset: min(maxOffset, CGFloat(top) * row), animated: false)
    }
    /// After a trackpad or wheel scroll the list settles on the nearest whole row.
    func restOnRow(animated: Bool = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        guard maxOffset > 0 else { return }
        scroll(toOffset: min(maxOffset, max(0, (contentView.bounds.minY / row).rounded() * row)), animated: animated)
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

/// The checklist's rows: the titles are drawn here, the circles are subviews (`ShellNotchView.blockChecks`).
final class NotchBlockRows: NSView {
    /// `error`: the origin refused the last change made here; drawn right of the title in the error colour.
    struct Entry: Equatable { var task: ShellNotchTask; var focus: Bool; var error: String? = nil }
    var entries: [Entry] = [] { didSet { if oldValue != entries { suffixes = Self.suffixes(entries); needsDisplay = true } } }
    /// Tasks the feed left out, counted on a last line «+N más en Deep Work» of the unfolded list (0: no line).
    var overflow = 0 { didSet { if oldValue != overflow { needsDisplay = true } } }
    /// The band above the first row kept for the scrolling list's fade (`NotchBlockList.inset`).
    var inset: CGFloat = 0 { didSet { if oldValue != inset { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    static let titleLeft: CGFloat = 30
    func titleRect(_ index: Int) -> NSRect {
        NSRect(x: Self.titleLeft, y: inset + CGFloat(index) * ShellNotchView.blockTaskRow + 4, width: bounds.width - Self.titleLeft - 8, height: 18)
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
    /// What a row draws, in the rows' coordinates: the title, the suffix after it and the refusal at the right, each fitted
    /// (with «…») to the room it gets.
    struct Layout: Equatable {
        var title: String, titleRect: NSRect
        var suffix: String?, suffixRect: NSRect
        var error: String?, errorRect: NSRect
    }
    static let suffixSize: CGFloat = 12, errorSize: CGFloat = 12
    func layout(_ index: Int) -> Layout {
        let entry = entries[index]
        var title = titleRect(index)
        var error: String?, errorRect = NSRect.zero
        if let reason = entry.error {
            // The refusal takes at most 60% of the row, the title keeps the rest.
            let room = title.width * 0.6
            let text = NotchText.fitted("⚠︎ " + reason, width: room - 2, size: Self.errorSize)
            let width = min(room, NotchText.width(text, size: Self.errorSize) + 2)
            error = text; errorRect = NSRect(x: title.maxX - width, y: title.minY + 1, width: width, height: 16)
            title.size.width -= width + 8
        }
        var suffix: String?, suffixRect = NSRect.zero
        if index < suffixes.count, let detail = suffixes[index] {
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
        return Layout(title: entry.task.title, titleRect: title, suffix: suffix, suffixRect: suffixRect, error: error, errorRect: errorRect)
    }
    override func draw(_ dirtyRect: NSRect) {
        // The task in focus semibold, a done one struck through; a shared title followed by its details, muted.
        for (index, entry) in entries.enumerated() {
            let row = layout(index)
            if let error = row.error {
                NotchText.draw(error, in: row.errorRect, size: Self.errorSize, weight: .medium, alignment: .right, color: Theme.error)
            }
            NotchText.draw(row.title, in: row.titleRect, size: 13, weight: entry.focus ? .semibold : .medium,
                           alpha: entry.task.done ? 0.5 : 1, color: Theme.white, strike: entry.task.done)
            if let suffix = row.suffix {
                NotchText.draw(suffix, in: row.suffixRect, size: Self.suffixSize, weight: .regular, alpha: entry.task.done ? 0.45 : 0.6, color: Theme.white)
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

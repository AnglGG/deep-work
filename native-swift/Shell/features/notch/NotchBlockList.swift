import AppKit

/// Bloque's checklist: one 26 pt row per task, its circle (a `NotchCheck`, the button) and its title (drawn). It lives in a
/// scroll view so the unfolded list («y N más») stays inside the panel's cap: folded it shows at most
/// `ShellNotchFeed.blockTaskLimit` rows and never scrolls; unfolded it scrolls, a faint fade marks the edge with more rows
/// past it, and a circle that takes keyboard focus scrolls its row into view. A scrolling list keeps a `fade`-tall band
/// inside each end and a viewport of whole rows between them, and rests on whole rows after a scroll: the fade then covers
/// only the sliver of the row past the edge, never a row that is meant to be read.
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
        // The scroll view is not flipped: its top edge is at maxY.
        topFade.frame = NSRect(x: 0, y: bounds.height - Self.fade, width: bounds.width, height: Self.fade)
        bottomFade.frame = NSRect(x: 0, y: 0, width: bounds.width, height: Self.fade)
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
    var entries: [Entry] = [] { didSet { if oldValue != entries { needsDisplay = true } } }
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
    override func draw(_ dirtyRect: NSRect) {
        // The task in focus semibold, a done one struck through.
        for (index, entry) in entries.enumerated() {
            var title = titleRect(index)
            if let error = entry.error {
                let text = "⚠︎ " + error
                let width = min(ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium)]).width) + 2,
                                title.width * 0.6)
                NotchText.draw(text, in: NSRect(x: title.maxX - width, y: title.minY + 1, width: width, height: 16), size: 12, weight: .medium,
                               alignment: .right, color: Theme.error)
                title.size.width -= width + 8
            }
            NotchText.draw(entry.task.title, in: title, size: 13, weight: entry.focus ? .semibold : .medium,
                           alpha: entry.task.done ? 0.5 : 1, color: Theme.white, strike: entry.task.done)
        }
        if overflow > 0 {
            NotchText.draw("+\(overflow) más en Deep Work", in: overflowRect.offsetBy(dx: 0, dy: 1), size: 12, weight: .regular, alpha: 0.6, color: Theme.white)
        }
    }
}

/// The fade on an edge of the scrolled checklist: black to clear, so a row cut by the edge reads as «more this way».
final class NotchListFade: NSView {
    let top: Bool
    init(top: Bool) { self.top = top; super.init(frame: .zero); isHidden = true }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        // Not flipped: angle 90 runs bottom to top.
        NSGradient(starting: .black.withAlphaComponent(top ? 0 : 0.9), ending: .black.withAlphaComponent(top ? 0.9 : 0))?.draw(in: bounds, angle: 90)
    }
}

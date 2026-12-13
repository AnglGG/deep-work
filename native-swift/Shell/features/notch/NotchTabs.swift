import AppKit

extension ShellNotchView {
    static let tabSymbols: [ShellNotchTab: (String, String)] = [
        .block: ("timer", "Bloque"), .music: ("music.note", "Música"),
        .tasks: ("checklist", "Tareas"), .rhythm: ("chart.bar.fill", "Ritmo")]
    /// The largest content a tab can have; each view is created at this size and then fitted.
    static var contentSize: NSSize { NSSize(width: ShellNotchState.tabsWidth - 2 * ShellNotchState.margin, height: ShellNotchState.maxContentHeight) }
    /// Content width of the open notch: its target width less the margins (from the state, not the animating
    /// bounds, so the opening spring moves the views without relaying them out).
    var contentWidth: CGFloat { CGFloat(state.width - 2 * ShellNotchState.margin) }
    var contentLeft: CGFloat { (bounds.width - contentWidth) / 2 }
    /// Right under the physical notch (2 pt), so the panel carries no black band above the tabs.
    func tabFrame(_ index: Int) -> NSRect { NSRect(x: tabsLeft + CGFloat(index) * 40, y: state.notchHeight + 2, width: 34, height: 28) }
    var tabsLeft: CGFloat { contentLeft - 4 }
    /// What each tab's content needs, so the panel ends 16 pt under it (no empty band).
    func contentHeight(for tab: ShellNotchTab) -> CGFloat {
        switch tab {
        case .block: return blockHeight
        case .music: return NotchMusicView.height(feed.nowPlaying)
        case .tasks:
            let view = tasksView
            return NotchTasksView.height(tasks: feed.tasks.filter { !(view?.removing.contains($0.id) ?? false) }, more: feed.moreTasks,
                                         canCreate: feed.canCreate, folded: view?.doneFolded ?? true, notice: feed.tasksUndo != nil,
                                         isDone: { task in view?.isDone(task) ?? task.done })
        case .rhythm: return NotchRhythmView.cardHeight
        }
    }
    /// Fits the panel to the shown tab; an open panel reshapes with the notch's spring.
    func fitContent() {
        guard state.tabsEnabled else { return }
        let height = Double(min(CGFloat(ShellNotchState.maxContentHeight), contentHeight(for: state.shownTab)))
        guard state.contentHeight != height else { return }
        state.contentHeight = height
        if state.isOpen { geometryChanged() }
    }
    func layoutTabs() {
        let open = state.isOpen && state.tabsEnabled
        guard open || !tabButtons.isEmpty else { return }
        let tabs = state.tabs, shown = state.shownTab
        for tab in ShellNotchTab.allCases {
            let index = tabs.firstIndex(of: tab)
            guard open, let index else { tabButtons[tab]?.isHidden = true; continue }
            let button = tabButtons[tab] ?? makeTabButton(tab)
            button.frame = tabFrame(index); button.isHidden = false
            button.contentTintColor = NSColor.white.withAlphaComponent(tab == shown ? 1 : 0.62)
            button.setAccessibilityValue(tab == shown ? "seleccionada" : nil)
        }
        let frame = NSRect(x: contentLeft, y: contentTop, width: contentWidth, height: CGFloat(state.contentHeight))
        if open && shown == .music && musicView == nil { let view = NotchMusicView(events: events); musicView = view; addSubview(view); view.nowPlaying = feed.nowPlaying }
        if open && shown == .tasks && tasksView == nil {
            let view = NotchTasksView(); tasksView = view; addSubview(view)
            view.complete = { [weak self] id in self?.events.complete(id) }
            view.create = { [weak self] title in self?.events.create(title) }
            view.editingChanged = { [weak self] editing in self?.editingChanged(editing) }
            view.switchTask = { [weak self] id in self?.events.switchTask?(id) }
            view.delete = { [weak self] id in self?.events.delete?(id) }
            view.canDelete = { [weak self] in self?.events.delete != nil }
            view.reshaped = { [weak self] in self?.fitContent() }
            view.undo = { [weak self] in self?.events.undoDelete() }
            view.update(tasks: feed.tasks, more: feed.moreTasks, canCreate: feed.canCreate)
            view.undoNotice = feed.tasksUndo
        }
        if open && shown == .rhythm && rhythmView == nil { let view = NotchRhythmView(); rhythmView = view; addSubview(view); view.rhythm = feed.rhythm }
        musicView?.events = events
        for (view, tab) in [(musicView as NSView?, ShellNotchTab.music), (tasksView, .tasks), (rhythmView, .rhythm)] {
            guard let view else { continue }
            if view.frame != frame { view.frame = frame }
            view.isHidden = !(open && shown == tab)
        }
        musicView?.active = open && shown == .music
        tasksView?.switchTitle = state.sessionActive && events.switchTask != nil ? feed.switchTitle : nil
        tasksView?.activeID = state.sessionActive ? feed.activeTaskID : nil
        rhythmView?.focus = state.presentation.deepMinutes.map { NotchRhythmView.minutesText($0) }
            ?? (state.presentation.today.hasPrefix("Hoy ") ? String(state.presentation.today.dropFirst(4)) : state.presentation.today)
    }
    func makeTabButton(_ tab: ShellNotchTab) -> NSButton {
        let (symbol, label) = Self.tabSymbols[tab]!
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)!
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .medium))!
        let button = NSButton(image: image, target: nil, action: nil)
        button.isBordered = false; button.imagePosition = .imageOnly; button.toolTip = label
        button.setAccessibilityLabel(label); button.setAccessibilityRole(.radioButton)
        let handler = NotchHandler { [weak self] in self?.state.tab = tab }
        handlers.append(handler); button.target = handler; button.action = #selector(NotchHandler.clicked)
        tabButtons[tab] = button; addSubview(button)
        return button
    }
    func drawTabSelection() {
        guard let index = state.tabs.firstIndex(of: state.shownTab) else { return }
        NSColor.white.withAlphaComponent(0.12).setFill()
        NSBezierPath(roundedRect: tabFrame(index), xRadius: 10, yRadius: 10).fill()
    }
    /// Typing a task holds the notch open; ending it folds the notch if the pointer already left.
    func editingChanged(_ editing: Bool) {
        state.editing = editing
        if !editing, let window, !NSMouseInRect(NSEvent.mouseLocation, window.frame, false) { state.expanded = false; geometryChanged() }
    }
}

/// Three bars that bounce while something plays. The animation runs in Core Animation and stops when paused,
/// hidden or with reduced motion, so a still notch costs nothing.
final class NotchEqualizer: NSView {
    private let bars = (0..<3).map { _ in CALayer() }
    var color: NSColor = .white { didSet { if oldValue != color { bars.forEach { $0.backgroundColor = color.cgColor } } } }
    var animating = false { didSet { if oldValue != animating { updateAnimation() } } }
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 12, height: 12))
        wantsLayer = true
        for (index, bar) in bars.enumerated() {
            bar.backgroundColor = color.cgColor; bar.cornerRadius = 1
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            bar.frame = CGRect(x: CGFloat(index) * 4 + 1, y: 0, width: 2, height: 12)
            bar.transform = CATransform3DMakeScale(1, [0.5, 0.9, 0.65][index], 1)
            layer?.addSublayer(bar)
        }
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    override var isFlipped: Bool { false }
    override var isHidden: Bool { didSet { if isHidden { animating = false } } }
    private func updateAnimation() {
        for (index, bar) in bars.enumerated() {
            guard animating else { bar.removeAllAnimations(); continue }
            let bounce = CABasicAnimation(keyPath: "transform.scale.y")
            bounce.fromValue = 0.25; bounce.toValue = 1
            bounce.duration = [0.42, 0.33, 0.5][index]; bounce.autoreverses = true; bounce.repeatCount = .infinity
            bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(bounce, forKey: "bounce")
        }
    }
}

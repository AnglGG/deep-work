import AppKit

extension ShellNotchView {
    static let tabSymbols: [ShellNotchTab: (String, String)] = [
        .block: ("timer", "Bloque"), .music: ("play.circle", "Música"),
        .tasks: ("checklist", "Tareas"), .rhythm: ("gauge.with.dots.needle.33percent", "Ritmo")]
    /// Size of every tab's content: fixed, so the opening animation moves the views without redrawing them.
    static var contentSize: NSSize { NSSize(width: ShellNotchState.tabsWidth - 40, height: ShellNotchState.tabsHeight - 50 - 18) }
    func tabFrame(_ index: Int) -> NSRect { NSRect(x: tabsLeft + CGFloat(index) * 40, y: state.notchHeight + 10, width: 34, height: 30) }
    var tabsLeft: CGFloat { (bounds.width - ShellNotchState.tabsWidth) / 2 + 18 }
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
        let size = Self.contentSize
        let frame = NSRect(x: (bounds.width - size.width) / 2, y: contentTop, width: size.width, height: size.height)
        if open && shown == .music && musicView == nil { let view = NotchMusicView(events: events); musicView = view; addSubview(view); view.nowPlaying = feed.nowPlaying }
        if open && shown == .tasks && tasksView == nil {
            let view = NotchTasksView(); tasksView = view; addSubview(view)
            view.complete = { [weak self] id in self?.events.complete(id) }
            view.create = { [weak self] title in self?.events.create(title) }
            view.editingChanged = { [weak self] editing in self?.editingChanged(editing) }
            view.update(tasks: feed.tasks, more: feed.moreTasks, canCreate: feed.canCreate)
        }
        if open && shown == .rhythm && rhythmView == nil { let view = NotchRhythmView(); rhythmView = view; addSubview(view); view.rhythm = feed.rhythm }
        musicView?.events = events
        for (view, tab) in [(musicView as NSView?, ShellNotchTab.music), (tasksView, .tasks), (rhythmView, .rhythm)] {
            guard let view else { continue }
            if view.frame != frame { view.frame = frame }
            view.isHidden = !(open && shown == tab)
        }
        musicView?.active = open && shown == .music
        rhythmView?.focus = state.presentation.today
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

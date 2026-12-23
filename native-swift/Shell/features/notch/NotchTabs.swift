import AppKit

extension ShellNotchView {
    static let tabSymbols: [ShellNotchTab: (String, String)] = [
        .block: ("timer", "Bloque"), .tasks: ("checklist", "Tareas"), .awake: ("cup.and.saucer", "Mantener despierto")]
    /// The largest content a tab can have; each view is created at this size and then fitted.
    static var contentSize: NSSize { NSSize(width: ShellNotchState.tabsWidth - 2 * ShellNotchState.margin, height: ShellNotchState.maxContentHeight) }
    /// Content width of the open notch: its target width less the margins (from the state, not the animating
    /// bounds, so the opening spring moves the views without relaying them out).
    var contentWidth: CGFloat { CGFloat(state.width - 2 * ShellNotchState.margin) }
    var contentLeft: CGFloat { (bounds.width - contentWidth) / 2 }
    /// Right under the physical notch (2 pt), so the panel carries no black band above the tabs.
    func tabFrame(_ index: Int) -> NSRect { NSRect(x: tabsLeft + CGFloat(index) * 40, y: state.notchHeight + 2, width: 34, height: 28) }
    var tabsLeft: CGFloat { contentLeft - 4 }
    /// Where the tabs end in the tab bar.
    var tabBarLeftEnd: CGFloat { tabFrame(state.tabs.count).minX }
    /// What each tab's content needs, so the panel ends 16 pt under it (no empty band).
    func contentHeight(for tab: ShellNotchTab) -> CGFloat {
        switch tab {
        case .block: return blockHeight
        case .awake: return NotchKeepAwakeView.height
        case .tasks:
            let view = tasksView
            return NotchTasksView.height(tasks: feed.tasks.filter { !(view?.removing.contains($0.id) ?? false) }, more: feed.moreTasks,
                                         canCreate: feed.canCreate, folded: view?.doneFolded ?? true, notice: feed.undo != nil,
                                         isDone: { [marks] task in marks.listedDone(task.id, feed: task.done) },
                                         refused: { [marks] task in task.error != nil || marks.hasLine(task.id) })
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
        layoutJoin(open: open)
        guard open || !tabButtons.isEmpty else { return }
        let tabs = state.tabs, shown = state.shownTab
        for tab in ShellNotchTab.allCases {
            let index = tabs.firstIndex(of: tab)
            guard open, let index else { tabButtons[tab]?.isHidden = true; continue }
            let button = tabButtons[tab] ?? makeTabButton(tab)
            button.frame = tabFrame(index); button.isHidden = false
            button.contentTintColor = NSColor.white.withAlphaComponent(tab == shown ? 1 : 0.62)
            button.setAccessibilityValue(tab == shown ? "seleccionada" : nil)
            if tab == .awake { keepAwakeIcon(button) }
        }
        let frame = NSRect(x: contentLeft, y: contentTop, width: contentWidth, height: CGFloat(state.contentHeight))
        if open && shown == .tasks && tasksView == nil {
            let view = NotchTasksView(); tasksView = view; addSubview(view)
            view.marks = marks
            view.complete = { [weak self] id in self?.events.complete(id) }
            view.create = { [weak self] title in self?.events.create(title) }
            view.editingChanged = { [weak self] editing in self?.editingChanged(editing) }
            view.switchTask = { [weak self] id in self?.events.switchTask?(id) }
            view.delete = { [weak self] id in self?.events.delete?(id) }
            view.canDelete = { [weak self] in self?.events.delete != nil }
            view.reshaped = { [weak self] in self?.fitContent() }
            view.undo = { [weak self] in self?.events.undo() }
            view.update(tasks: feed.tasks, more: feed.moreTasks, canCreate: feed.canCreate)
            view.undoNotice = feed.undo
        }
        if open && shown == .awake && keepAwakeView == nil {
            let view = NotchKeepAwakeView(frame: frame); keepAwakeView = view; addSubview(view)
            view.toggled = { [weak self] on in self?.events.keepAwakeSwitch(on) }
            view.chose = { [weak self] index in self?.events.keepAwakeDuration(index) }
            view.displaySleepsChanged = { [weak self] sleeps in self?.events.keepAwakeDisplaySleeps(sleeps) }
            if let content = feed.keepAwake { view.content = content }
        }
        if let keepAwakeView {
            if keepAwakeView.frame != frame { keepAwakeView.frame = frame }
            keepAwakeView.isHidden = !(open && shown == .awake)
        }
        if let tasksView {
            if tasksView.frame != frame { tasksView.frame = frame }
            tasksView.isHidden = !(open && shown == .tasks)
        }
        tasksView?.switchTitle = state.sessionActive && events.switchTask != nil ? feed.switchTitle : nil
        tasksView?.activeID = state.sessionActive ? feed.activeTaskID : nil
    }
    /// «Unirse · Reunión», in the empty middle of the tab bar: the same place on every tab, away from Pausar and Terminar.
    private func layoutJoin(open: Bool) {
        guard let button = buttons["join"] as? NotchButton else { return }
        button.isHidden = !open || feed.join == nil
        guard open, let title = feed.join else { return }
        let end = !state.sessionActive ? contentLeft + contentWidth : (state.shownTab == .block ? blockStatusRect.minX - 14 : sessionSummaryLeft) - 12
        button.caption = "Unirse"
        let room = end - tabBarLeftEnd - 12 - button.pillWidth
        if room > 50 { button.caption = NotchText.fitted("Unirse · " + title, width: room + NotchText.width("Unirse", size: 12, weight: .semibold), size: 12, weight: .semibold) }
        button.setAccessibilityLabel("Unirse a «\(title)»"); button.toolTip = "Unirse a «\(title)»"
        button.frame = NSRect(x: end - button.pillWidth, y: tabFrame(0).midY - 12, width: button.pillWidth, height: 24)
    }
    /// The cup fills while «Mantener despierto» is on, so it is seen from any tab.
    func keepAwakeIcon(_ button: NSButton) {
        let on = feed.keepAwake?.on == true, symbol = on ? "cup.and.saucer.fill" : "cup.and.saucer"
        guard button.identifier?.rawValue != symbol else { return }
        button.identifier = NSUserInterfaceItemIdentifier(symbol)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Mantener despierto")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .medium))
        button.toolTip = on ? "Mantener despierto: activado" : "Mantener despierto"
    }
    func makeTabButton(_ tab: ShellNotchTab) -> NSButton {
        let (symbol, label) = Self.tabSymbols[tab]!
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)!
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .medium))!
        let button = NotchTabButton(image: image, target: nil, action: nil)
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

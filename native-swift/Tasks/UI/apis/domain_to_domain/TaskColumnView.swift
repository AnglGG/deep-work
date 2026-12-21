import AppKit

/// Tasks column: tabs Ahora · Bandeja · Todavía no · Todo, the day's load, the risk notice and the grouped rows. Pure
/// presentation: inputs are plain values set with `update`, every action leaves through a callback. The
/// composition turns edits into a confirmed `TaskWriteUnit` and feeds the resulting per-task states back.
public final class TaskColumnView: NSView {
    public private(set) var items: [TaskItem] = []
    public private(set) var today: Date
    public private(set) var states: [String: TaskRowState] = [:]
    public private(set) var context = TaskColumnContext()
    public private(set) var tab: TaskTab = .now
    public let calendar: Calendar
    /// Shown instead of the rows while no task source is connected («Conecta Todoist o Notion para ver tus tareas»).
    public var emptyHint: String? { didSet { if emptyHint != oldValue { render() } } }
    /// How to add a task, under an empty tab («⌥Espacio para apuntar»); nil shows only the empty message.
    public var captureHint: String? { didSet { if captureHint != oldValue { render() } } }
    /// While `emptyHint` shows: «Abrir Ajustes» under it, which runs this (nil: no button).
    public var onConnect: (() -> Void)? { didSet { render() } }

    public var onComplete: (String) -> Void = { _ in }
    public var onEdit: (String, [TaskChange]) -> Void = { _, _ in }
    public var onStart: (String, Int?) -> Void = { _, _ in }
    public var onSelectTab: (TaskTab) -> Void = { _ in }
    public var onKeepMine: (String) -> Void = { _ in }
    /// The risk notice's «Ignorar».
    public var onAlertIgnore: () -> Void = {}
    /// Projects (Proyectos): list, each task's project, filter and grouping. The header filter shows only while
    /// there is a project list.
    public var projects = TaskProjects() { didSet { if projects != oldValue { render() } } }
    /// A new filter (empty: every project), chosen in the menu, with its ✕ or «Ver todos».
    public var onFilterProjects: (Set<String>) -> Void = { _ in }
    public var onGroupByProject: (Bool) -> Void = { _ in }
    /// «Editar proyectos en Ajustes…».
    public var onEditProjects: () -> Void = {}
    /// «+ Añadir tarea»: the title and the tab's day (nil in the Bandeja).
    public var onCreate: (String, TaskDue?) -> Void = { _, _ in }
    /// «Abrir en Todoist ↗» on a task's detail card: the task id.
    public var onOpen: (String) -> Void = { _ in }
    /// A detail card opened on a task without a synced description (Notion keeps it in the page body): the task id.
    /// The answer comes back through `setNotes(_:for:version:)`; each task version is asked once.
    public var onLoadNotes: ((String) -> Void)?
    /// Where «+ Añadir tarea» creates («Todoist»); nil hides it (nothing connected to create in).
    public var createIn: String? { didSet { if createIn != oldValue { render() } } }
    /// Bandeja única (diseño B): no tab tray; one list «En curso · P1 · P2 · P3 · Sin prioridad · Más adelante ▸ · Hecho».
    /// There is no hidden tab: the tab stays «Ahora» whatever `select(_:)` is asked, so «+ Añadir tarea» always creates
    /// for today («↵ crea … para hoy») and locating a task (`reveal`) only scrolls to it, focuses and marks it.
    public var unified = false { didSet { if unified != oldValue { if unified { tab = .now }; render() } } }
    /// «Más adelante» unfolded.
    public private(set) var laterOpen = false
    let laterToggle: TaskButton

    let style = TaskStyle()
    private(set) var tabButtons: [TaskTab: TaskButton] = [:]
    let scroll = NSScrollView()
    let document = TaskDocumentView()
    public var onShowGap: (DateInterval) -> Void = { _ in }
    let showGap: TaskButton
    let alertIgnore: TaskButton
    let filterButton: TaskFilterButton
    private(set) var projectMenu: TaskProjectMenu?
    private let catcher = TaskMenuCatcher()
    /// «N tareas de otros proyectos ocultas» and its «Ver todos», at the end of the filtered list.
    let showAll: TaskButton
    let addRow: TaskAddRow
    /// The empty state's one action: «Abrir Ajustes» with no origin, «Ver la bandeja · N» on an empty Hoy.
    let emptyAction: TaskButton
    /// Tasks of the visible tab whatever the filter, and those the filter hides.
    private(set) var tabTotal = 0, hiddenCount = 0
    private var projectCounts: [String: Int] = [:]
    private(set) var rows: [String: TaskRowView] = [:]
    private(set) var listing: TaskListing
    /// The bandeja's tasks in the order it shows them (other lists of tasks, like a block's picker, follow it).
    public var orderedIDs: [String] { listing.sections.flatMap(\.items).map(\.id) }

    public init(frame: NSRect, today: Date, calendar: Calendar = .current) {
        self.today = today; self.calendar = calendar
        listing = TaskListing(tab: .now, items: [], today: today, calendar: calendar)
        showGap = TaskButton(.quiet, title: "Ver hueco", label: "Ver hueco en la agenda", style: style) {}
        alertIgnore = TaskButton(.quiet, title: "Ignorar esta", label: "Ignorar solo esta tarea", style: style) {}
        filterButton = TaskFilterButton(style: style)
        showAll = TaskButton(.link, title: "Ver todos", label: "Ver las tareas de todos los proyectos", style: style) {}
        addRow = TaskAddRow(style: style)
        emptyAction = TaskButton(.text(prominent: true), title: "", label: "", style: style) {}
        laterToggle = TaskButton(.link, title: "", label: "Mostrar u ocultar las tareas de más adelante", style: style) {}
        super.init(frame: frame)
        laterToggle.handler = { [weak self] in self?.toggleLater() }
        document.addSubview(laterToggle)
        addRow.onCreate = { [weak self] title in self?.create(title) }
        addRow.preview = { [weak self] text in self?.createPreview(text) }
        addRow.onResize = { [weak self] in self?.layoutRows() }
        emptyAction.handler = { [weak self] in self?.runEmptyAction() }
        document.addSubview(emptyAction)
        filterButton.onOpen = { [weak self] in self?.toggleMenu() }
        filterButton.onClear = { [weak self] in self?.chooseFilter([]) }
        showAll.handler = { [weak self] in self?.chooseFilter([]) }
        catcher.onClose = { [weak self] in self?.closeMenu() }
        addSubview(filterButton)
        document.style = style
        for tab in TaskTab.allCases {
            let button = TaskButton(.tab(selected: tab == self.tab), title: tab.title, label: tab.title, style: style) { [weak self] in self?.select(tab) }
            addSubview(button); tabButtons[tab] = button
        }
        alertIgnore.handler = { [weak self] in self?.onAlertIgnore() }
        addSubview(alertIgnore)
        showGap.handler = { [weak self] in
            guard let self, let gap = context.alert?.gap else { return }
            onShowGap(gap)
        }
        addSubview(showGap)
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .noBorder
        scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = document
        scroll.contentView.postsBoundsChangedNotifications = true
        scrollToken = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView,
                                                             queue: .main) { [weak self] _ in self?.followDetail(); self?.scrolled() }
        document.addSubview(showAll)
        document.addSubview(addRow)
        addSubview(scroll)
        addSubview(edge)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Tareas")
        render()
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit {
        if let scrollToken { NotificationCenter.default.removeObserver(scrollToken) }
        if let detailMonitor { NSEvent.removeMonitor(detailMonitor) }
    }
    public override var isFlipped: Bool { true }
    private var scrollToken: NSObjectProtocol?

    public func update(items: [TaskItem], today: Date, states: [String: TaskRowState] = [:],
                       context: TaskColumnContext = TaskColumnContext()) {
        // The organizer renders every minute and after every refresh: the same tasks on the same day change nothing,
        // so the list keeps its frames (and its scroll) and nothing is laid out or drawn again.
        let sameDay = calendar.isDate(today, inSameDayAs: self.today)
        guard items != self.items || states != self.states || context != self.context || !sameDay else { return }
        let blocksChanged = context.blocks != self.context.blocks
        self.items = items; self.today = today; self.states = states; self.context = context
        // A row's «Añadir al bloque …» actions follow the blocks offered, even when the task itself did not change.
        if blocksChanged { rows.values.forEach { $0.refreshActions() } }
        render()
    }

    public var onPlan: ((String) -> Void)?
    /// «Añadir a un bloque ▸» on a row (task id, block id): the same as dropping the task on that block.
    public var onAddToBlock: ((String, String) -> Void)?
    public var onFocusTask: (String?) -> Void = { _ in }
    public var onReturnFromResult: () -> Bool = { false }
    public var position: CGFloat {
        get { scroll.contentView.bounds.minY }
        set {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, min(newValue, document.bounds.height - scroll.contentSize.height))))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    /// Show the exact match, even for a subtask or a project hidden by the current filter.
    private var resultID: String?
    @discardableResult public func reveal(_ id: String) -> Bool {
        guard items.contains(where: { $0.id == id }) else { return false }
        let replacing = resultID != nil && resultID != id
        resultID = id
        if replacing || rows[id] == nil { render() }
        return focusRow(id)
    }
    @discardableResult public func focusRow(_ id: String) -> Bool {
        guard let row = rows[id] else { return false }
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(row)
        row.scrollToVisible(row.bounds)
        onFocusTask(id)
        return true
    }
    public func clearResult() {
        if resultID != nil { resultID = nil; render() }
        onFocusTask(nil)
    }
    /// Folds or unfolds «Más adelante» (Bandeja única).
    public func toggleLater() { laterOpen.toggle(); render() }

    /// Shows a tab (the tab tray). In the bandeja única there are no tabs and this changes nothing: no tab, no result
    /// cleared, no `onSelectTab`; a located task is shown by `reveal(_:)` alone.
    public func select(_ tab: TaskTab) {
        guard !unified, tab != self.tab else { return }
        resultID = nil; onFocusTask(nil)
        self.tab = tab; render(); onSelectTab(tab)
    }

    /// The day «+ Añadir tarea» gives a new task on the visible tab: today on Ahora, tomorrow on Todavía no, none
    /// (the Bandeja) on Bandeja and Todo. Always today in the bandeja única, whatever was located or selected before.
    var createDue: TaskDue? {
        switch unified ? .now : tab {
        case .now: TaskDue(date: TaskText.dayKey(today, calendar))
        case .later: TaskDue(date: TaskText.dayKey(TaskText.shift(today, 1, calendar), calendar))
        case .inbox, .all: nil
        }
    }
    /// The title typed, with a date written at its end taking the place of the tab's day.
    func create(_ text: String) {
        let parsed = TaskText.quickAdd(text, base: createDue, today: today, calendar: calendar)
        onCreate(parsed.title, parsed.due)
    }
    /// «viernes 13 nov 10:00» while the typed text carries its own date; nil while it takes the tab's.
    func createPreview(_ text: String) -> String? {
        let due = TaskText.quickAdd(text, base: createDue, today: today, calendar: calendar).due
        guard let due, due != createDue else { return nil }
        return TaskText.due(due, today: today, calendar: calendar)
    }
    /// Opens «+ Añadir tarea» (N on the column).
    public func beginAdding() { guard showsAdd else { return }; addRow.open(); addRow.scrollToVisible(addRow.bounds) }
    var showsAdd: Bool { createIn != nil && emptyHint == nil }
    /// Open tasks of a tab, as its title counts them («Bandeja · 6»).
    public func openCount(_ tab: TaskTab) -> Int { TaskListing.openCount(tab, items: items, today: today, calendar: calendar) }

    /// The row under the pointer, as the pointer shows it (offscreen renders and checks).
    public func showHover(_ id: String?) { for (key, row) in rows { row.hovered = key == id } }

    // MARK: Rendering

    /// Mockup: padding 16 16 12, tabs 25 in a 2 px tray, gap 12, load 14 + 6 + 4, gap 12, notice.
    static let padding: CGFloat = 16, tabsHeight: CGFloat = 25, loadHeight: CGFloat = 24, gap: CGFloat = 12

    var projectsShown: Bool { !projects.list.isEmpty }

    func render() {
        let projects = projects
        let first: (TaskItem) -> Bool = { projects.isFirst($0.id) }
        let laterOpen = laterOpen, unified = unified, today = today, calendar = calendar, context = context
        func makeListing(_ items: [TaskItem]) -> TaskListing {
            unified ? TaskListing.unified(items: items, today: today, calendar: calendar, context: context, laterOpen: laterOpen, first: first)
                : TaskListing(tab: tab, items: items, today: today, calendar: calendar, context: context, first: first)
        }
        let full = makeListing(items)
        let fullItems = full.sections.flatMap(\.items)
        tabTotal = fullItems.count
        projectCounts = Dictionary(grouping: fullItems.compactMap { projects.of[$0.id] }, by: { $0 }).mapValues(\.count)
        listing = projects.filter.isEmpty ? full
            : makeListing(items.filter { projects.shows($0.id) })
        if projects.grouped && projectsShown { listing.sections = listing.grouped(by: projects) }
        renderRunning()
        hiddenCount = tabTotal - listing.sections.reduce(0) { $0 + $1.items.count }
        filterButton.isHidden = !projectsShown
        filterButton.projects = projects; filterButton.count = tabTotal - hiddenCount; filterButton.open = projectMenu != nil
        projectMenu?.projects = projects; projectMenu?.counts = projectCounts; projectMenu?.total = tabTotal
        showAll.isHidden = projects.filter.isEmpty || emptyHint != nil
        addRow.isHidden = !showsAdd; addRow.destination = createIn ?? ""
        // The bandeja única names the day a new task gets, so nothing about it is hidden.
        addRow.defaultDay = unified ? createDue.flatMap { TaskText.due($0, today: today, calendar: calendar) } : nil
        if !showsAdd { addRow.close() }
        let counted = projects.filter.isEmpty ? items : items.filter { projects.shows($0.id) }
        let counts = TaskListing.openCounts(items: counted, today: today, calendar: calendar)
        for button in tabButtons.values { button.isHidden = unified }
        for (tab, button) in tabButtons {
            // Only the Bandeja names its count: «Bandeja · 6» (of the filtered projects).
            let count = counts[tab] ?? 0
            button.title = tab == .inbox && count > 0 ? "\(tab.title) · \(count)" : tab.title
            button.kind = .tab(selected: tab == self.tab)
            button.setAccessibilityLabel(count == 1 ? "\(tab.title), 1 tarea" : "\(tab.title), \(count) tareas")
        }
        let alert = tab == .now ? context.alert : nil
        alertIgnore.isHidden = alert == nil
        showGap.isHidden = alert?.gap == nil
        if let gap = alert?.gap {
            let start = calendar.dateComponents([.hour, .minute], from: gap.start)
            showGap.title = String(format: "Ver hueco · %02d:%02d", start.hour ?? 0, start.minute ?? 0)
            showGap.setAccessibilityLabel(showGap.title + ", " + TaskText.duration(Int(gap.duration / 60)))
        }
        if let resultID, !listing.sections.contains(where: { $0.items.contains { $0.id == resultID } }),
           let match = items.first(where: { $0.id == resultID }) {
            let note = projects.shows(resultID) ? "Resultado · Esc para volver" : "Fuera del filtro · Esc para volver"
            listing.sections.insert(TaskSection(title: note, items: [match]), at: 0)
        }
        var visible: [String: TaskRowView] = [:]
        let listed = emptyHint == nil ? listing.sections.flatMap(\.items) : []
        let missing = Set(tab == .now ? context.today?.missing.map(\.id) ?? [] : [])
        // Under its project's header («Budgy · 2») a row repeats neither the name nor the logo: grey dot, «Notion Budgy · …».
        let headed = Set(listing.sections.filter { $0.project != nil }.flatMap { section in
            section.items.filter { projects.of[$0.id] == section.project?.name }.map(\.id)
        })
        for item in listed {
            let row = rows[item.id] ?? makeRow(item)
            row.today = today; row.hoverSuspended = scrolling
            let project = projects.project(item.id), underHeader = headed.contains(item.id)
            row.configure(item: item, children: listing.children[item.id] ?? [], state: states[item.id],
                          active: item.id == context.activeID,
                          meta: listing.meta(item, context: context, tab: tab, project: project, underHeader: underHeader),
                          project: underHeader ? nil : project, projectsShown: projectsShown, placeholder: missing.contains(item.id),
                          switching: context.switching, header: underHeader ? project?.name : nil)
            visible[item.id] = row
        }
        for (id, row) in rows where visible[id] == nil { row.removeFromSuperview() }
        rows = visible
        if let id = detailID { rows[id] == nil ? closeDetail() : showDetail(id) }
        needsDisplay = true
        layoutFrames()
    }

    private func makeRow(_ item: TaskItem) -> TaskRowView {
        let row = TaskRowView(item: item, today: today, calendar: calendar, compact: false, style: style)
        row.onComplete = { [weak self] in self?.onComplete($0) }
        row.onEdit = { [weak self] in self?.onEdit($0, $1) }
        row.onStart = { [weak self] in self?.onStart($0, $1) }
        row.onKeepMine = { [weak self] in self?.onKeepMine($0) }
        row.onResize = { [weak self] in self?.layoutRows() }
        row.onMove = { [weak self, weak row] step in if let self, let row { moveFocus(from: row, by: step) } }
        let id = item.id
        row.onShowDetail = { [weak self] in guard let self else { return }; detailID == id ? closeDetail() : showDetail(id) }
        row.onFocus = { [weak self] in self?.onFocusTask(id) }
        if onPlan != nil { row.onPlan = { [weak self] in self?.onPlan?(id) } }
        row.blockOptions = { [weak self] in self?.context.blocks ?? [] }
        row.onAddToBlock = { [weak self] block in self?.onAddToBlock?(id, block) }
        row.onDismissDetail = { [weak self] in
            guard let self else { return false }
            if detail != nil { closeDetail(); return true }
            if onReturnFromResult() { return true }
            onFocusTask(nil); return false
        }
        document.addSubview(row)
        return row
    }

    public override func layout() {
        super.layout()
        layoutFrames()
    }

    /// The load line for the visible tab: «5 h 30 planificadas» · «1 h libre», or the Bandeja's counts.
    var load: (left: String, right: String, ratio: CGFloat, excess: Int)? {
        switch tab {
        case .now:
            guard let capacity = context.capacities[tab] else { return nil }
            return TaskText.load(capacity)
        case .inbox, .later:
            if let capacity = context.capacities[tab] { return TaskText.load(capacity) }
            guard emptyHint == nil else { return nil }
            let groups = TaskGroups.groups(for: today, items: items.filter { $0.parentID == nil && projects.shows($0.id) }, calendar: calendar)
            let dated = groups.tomorrow.count + groups.later.count, parked = groups.waiting.count + groups.someday.count
            return tab == .inbox ? ("\(groups.inbox.count) sin ordenar", "\(dated + parked) en Todavía no", 0, 0)
                : ("\(dated) con día", "\(parked) en espera o Algún día", 0, 0)
        case .all: return nil
        }
    }
    var alertText: NSAttributedString? {
        guard tab == .now, let alert = context.alert else { return nil }
        let text = NSMutableAttributedString(string: alert.title, attributes: alertAttributes(.semibold))
        text.append(NSAttributedString(string: " " + alert.text, attributes: alertAttributes(.regular)))
        return text
    }
    private func alertAttributes(_ weight: NSFont.Weight) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle(); paragraph.minimumLineHeight = 18; paragraph.maximumLineHeight = 18
        return [.font: style.font(13, weight), .foregroundColor: style.foreground, .paragraphStyle: paragraph,
                .baselineOffset: (18 - (style.font(13).ascender - style.font(13).descender)) / 2]
    }
    private(set) var alertFrame: NSRect = .zero
    private(set) var headerHeight: CGFloat = 0

    /// TareasV2: with projects the header is padding 12 16, the 32 px filter, gap 12, then the tabs.
    static let filterHeight: CGFloat = 32
    var tabsTop: CGFloat { headingHeight + (projectsShown ? 12 + Self.filterHeight + Self.gap : Self.padding) }
    /// The load line's top: under the tab tray, or first under the header in the Bandeja única (no tray).
    var loadTop: CGFloat { unified ? tabsTop : tabsTop + Self.tabsHeight + 4 + Self.gap }
    /// The card's title («Tareas», 24 bold) above everything; nil keeps the plain column.
    public var heading: String? { didSet { if heading != oldValue { needsLayout = true; needsDisplay = true } } }
    static let headingFont = NSFont.systemFont(ofSize: 28, weight: .bold)
    /// The 72 px header every card shares (title line 24…58); the tabs' own padding follows it.
    var headingHeight: CGFloat { heading == nil ? 0 : 72 - Self.padding }

    private func layoutFrames() {
        let p = Self.padding, inner = bounds.width - 1 - 2 * p
        filterButton.frame = NSRect(x: p - 8, y: headingHeight + 12, width: inner + 16, height: Self.filterHeight)
        // Four tabs share the tray by their titles' widths («Bandeja · 12» needs more than «Todo»), the spare space evenly.
        var x = p + 2
        let tabs = TaskTab.allCases, available = inner - 4 - CGFloat(tabs.count - 1) * 4
        let natural = tabs.map { style.width(tabButtons[$0]!.title, style.font(12, .semibold)) + 12 }
        let spare = (available - natural.reduce(0, +)) / CGFloat(tabs.count)
        let scale = spare < 0 ? available / natural.reduce(0, +) : 1
        for (tab, width) in zip(tabs, natural) {
            let tabWidth = (spare < 0 ? width * scale : width + spare).rounded(.down)
            tabButtons[tab]!.frame = NSRect(x: x, y: tabsTop + 2, width: tabWidth, height: Self.tabsHeight); x += tabWidth + 4
        }
        var y = unified ? tabsTop : tabsTop + Self.tabsHeight + 4
        if load != nil { y = loadTop + Self.loadHeight }
        if let text = alertText {
            let textHeight = ceil(text.boundingRect(with: NSSize(width: inner - 26, height: 1000), options: [.usesLineFragmentOrigin]).height)
            let height = 1 + 10 + textHeight + 8 + 24 + 10 + 1
            alertFrame = NSRect(x: p, y: y + Self.gap, width: inner, height: height); y = alertFrame.maxY
            alertIgnore.frame = NSRect(x: p + 13, y: alertFrame.maxY - 11 - 24, width: style.width(alertIgnore.title, style.font(12)) + 12, height: 24)
            showGap.frame = NSRect(x: alertIgnore.frame.maxX + 6, y: alertIgnore.frame.minY,
                width: max(0, alertFrame.maxX - 10 - alertIgnore.frame.maxX - 6), height: 24)
        } else { alertFrame = .zero }
        headerHeight = y + (heading == nil ? 12 : 4)
        scroll.frame = NSRect(x: 0, y: headerHeight, width: bounds.width - 1, height: max(0, bounds.height - headerHeight))
        edge.frame = NSRect(x: 0, y: headerHeight, width: scroll.frame.width, height: TaskScrollEdge.height)
        layoutRows()
        updateEdge()
    }

    /// Group titles 12 medium with padding 12 above and 8 below; rows are cards 8 px apart.
    static let sectionHeight: CGFloat = 12 + 15 + 12
    /// Rows are separate cards: this gap between them.
    static let rowGap: CGFloat = 8
    /// The rows' inset from the card's edges.
    static let rowInset: CGFloat = 16
    /// The hidden note: margin 12 8 0, a hair line, padding-top 12, one 12 px line.
    static let hiddenHeight: CGFloat = 12 + 1 + 12 + 15
    /// Passes of `layoutRows` (checks: an identical render lays nothing out).
    private(set) var layoutPasses = 0
    func layoutRows() {
        layoutPasses += 1
        let width = scroll.contentSize.width > 0 ? scroll.contentSize.width : bounds.width - 1
        var y: CGFloat = 0, first = true, titled = false
        if showsAdd {
            addRow.frame = NSRect(x: Self.rowInset, y: 0, width: width - 2 * Self.rowInset, height: addRow.preferredHeight)
            y = addRow.frame.maxY + Self.rowGap
        }
        var sections: [(String, CGFloat, TaskProject?, Bool)] = []
        for section in emptyHint == nil ? listing.sections : [] {
            if var title = section.title {
                if TaskListing.isToday(section), let date = context.today?.carriedFrom {
                    title += " · del " + date.split(separator: "-").reversed().joined(separator: "/")
                }
                if !first { y += 1 }
                if TaskListing.isLater(section) {
                    laterToggle.frame = NSRect(x: Self.rowInset - 4, y: y + 6, width: width - 2 * Self.rowInset + 8, height: Self.sectionHeight - 8)
                    laterToggle.setAccessibilityLabel(title.replacingOccurrences(of: " ▸", with: "").replacingOccurrences(of: " ▾", with: "")
                        + (laterOpen ? ", desplegado" : ", plegado"))
                }
                sections.append((title, y, section.project, section.urgent)); y += Self.sectionHeight; first = false; titled = true
            }
            for item in section.items {
                guard let row = rows[item.id] else { continue }
                if !first && !titled { y += Self.rowGap }; titled = false
                row.frame.size.width = width - 2 * Self.rowInset
                let height = row.preferredHeight
                row.frame = NSRect(x: Self.rowInset, y: y, width: width - 2 * Self.rowInset, height: height); y += height; first = false
            }
        }
        laterToggle.isHidden = !(emptyHint == nil && listing.sections.contains(where: TaskListing.isLater))
        document.sections = sections
        document.empty = emptyHint ?? (listing.sections.isEmpty ? emptyText : nil)
        document.emptyTop = showsAdd ? y + 16 : 24
        // An empty tab says what to do next: how to add a task and, when there is one, a single action. With a project
        // filter the hidden-tasks note takes that place.
        let bare = document.empty != nil && projects.filter.isEmpty
        document.emptyDetail = bare && emptyHint == nil ? captureHint : nil
        let action = bare ? emptyActionTitle : nil
        emptyAction.isHidden = action == nil
        if let action {
            emptyAction.title = action; emptyAction.setAccessibilityLabel(action)
            let buttonWidth = style.width(action, style.font(11, .medium)) + 24
            let top = document.emptyTop + 17 + (document.emptyDetail == nil ? 0 : 4 + 15) + 12
            emptyAction.frame = NSRect(x: ((width - buttonWidth) / 2).rounded(), y: top, width: buttonWidth, height: 24)
            y = max(y, emptyAction.frame.maxY)
        }
        document.hiddenNote = nil
        if !projects.filter.isEmpty && emptyHint == nil {
            let top = listing.sections.isEmpty ? document.emptyTop + 17 : y
            let note = NSRect(x: 16, y: top + 12, width: width - 32, height: Self.hiddenHeight - 12)
            document.hiddenNote = (hiddenCount == 1 ? "1 tarea de otros proyectos oculta" : "\(hiddenCount) tareas de otros proyectos ocultas", note)
            let linkWidth = style.width("Ver todos", style.font(12))
            showAll.frame = NSRect(x: note.maxX - linkWidth, y: note.minY + 13, width: linkWidth, height: 15)
            y = note.maxY
        }
        document.frame = NSRect(x: 0, y: 0, width: width, height: max(y + 8, scroll.contentSize.height))
        document.needsDisplay = true
    }

    var emptyText: String {
        switch tab {
        case .now: "Nada para ahora"
        case .inbox: "Todo ordenado: la bandeja está vacía"
        case .later: "Nada aparcado para más tarde"
        case .all: "No hay tareas abiertas"
        }
    }

    /// The empty state's action, if any: connect an origin, or bring the Bandeja's tasks into an empty Ahora.
    var emptyActionTitle: String? {
        if emptyHint != nil { return onConnect == nil ? nil : "Abrir Ajustes" }
        guard tab == .now, !unified else { return nil }
        let inbox = TaskListing.openCount(.inbox, items: items, today: today, calendar: calendar)
        return inbox > 0 ? "Ver la bandeja · \(inbox)" : nil
    }
    func runEmptyAction() {
        if emptyHint != nil { onConnect?() } else { select(.inbox) }
    }

    /// «En marcha» over Ahora's groups: the task of the session in progress. Shown only on Ahora and only while there is one.
    private func renderRunning() {
        guard tab == .now, emptyHint == nil else { return }
        listing.pinActive(context.activeID)
    }

    /// Rows in display order, for keyboard moves.
    var orderedRows: [TaskRowView] { listing.sections.flatMap(\.items).compactMap { rows[$0.id] } }

    private func moveFocus(from row: TaskRowView, by step: Int) {
        let ordered = orderedRows
        guard let index = ordered.firstIndex(where: { $0 === row }), ordered.indices.contains(index + step) else { return }
        let next = ordered[index + step]
        window?.makeFirstResponder(next)
        next.scrollToVisible(next.bounds)
    }

    // MARK: Scrolling

    /// How long after the last scroll event the rows show their hover again.
    static var hoverSettle: TimeInterval = 0.15
    /// The list is moving (a scroll event less than `hoverSettle` ago): no row shows its hover.
    private(set) var scrolling = false
    private var settle: DispatchWorkItem?
    private var lastOffset: CGFloat = 0
    /// The fade under the header: rows slide under it instead of being cut by a hard edge.
    let edge = TaskScrollEdge()

    /// Each scroll step: hover waits until the list stops; the header's fade follows the offset.
    func scrolled() {
        let offset = scroll.contentView.bounds.origin.y
        guard offset != lastOffset else { return }
        lastOffset = offset
        updateEdge()
        if !scrolling { scrolling = true; for row in rows.values { row.hoverSuspended = true } }
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.endScroll() }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hoverSettle, execute: work)
    }
    func endScroll() {
        settle = nil; scrolling = false
        for row in rows.values { row.settleHover(); row.hoverSuspended = false }
    }
    private func updateEdge() {
        edge.color = surface ?? style.background; edge.line = style.line
        edge.strength = min(1, max(0, scroll.contentView.bounds.origin.y / 16))
    }

    /// The 1 px line on the right edge; off when the column sits in its own card.
    public var drawsEdge = true { didSet { needsDisplay = true } }
    /// The fill behind the column; nil keeps the task style's surface (the organizer lays it straight on its canvas).
    public var surface: NSColor? { didSet { needsDisplay = true; updateEdge() } }

    public override func draw(_ dirtyRect: NSRect) {
        (surface ?? style.background).setFill(); bounds.fill()
        if drawsEdge { style.line.setFill(); NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill() }
        let p = Self.padding, inner = bounds.width - 1 - 2 * p
        if let heading { style.line(heading, x: p + 8, top: 22, width: inner, height: 38, font: Self.headingFont, color: style.foreground) }
        if !unified {
            style.tray.setFill(); NSBezierPath(continuousRect: NSRect(x: p, y: tabsTop, width: inner, height: Self.tabsHeight + 4), radius: 8).fill()
            if let selected = tabButtons[tab] { style.pill(selected.frame) }
        }
        if let load {
            let top = loadTop, font = style.digits(12)
            // Over the day: the excess reads in the foreground at medium weight, never in a new colour.
            let rightFont = load.excess > 0 ? NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium) : font
            let rightWidth = min(style.width(load.right, rightFont), inner * 0.6)
            style.line(load.right, x: p + inner - rightWidth, top: top, width: rightWidth, height: 14, font: rightFont,
                       color: load.excess > 0 ? style.foreground : style.muted, alignment: .right)
            style.line(load.left, x: p, top: top, width: inner - rightWidth - 8, height: 14, font: font, color: style.foreground)
            let track = NSRect(x: p, y: top + 14 + 6, width: inner, height: 4)
            style.track.setFill(); NSBezierPath(continuousRect: track, radius: 2).fill()
            if load.ratio > 0 {
                style.foreground.setFill()
                NSBezierPath(continuousRect: NSRect(x: p, y: track.minY, width: (inner * min(1, load.ratio)).rounded(), height: 4), radius: 2).fill()
            }
        }
        if let text = alertText, alertFrame != .zero {
            let box = NSBezierPath(continuousRect: alertFrame.insetBy(dx: 0.5, dy: 0.5), radius: 13.5)
            style.alertBackground.setFill(); box.fill(); style.alertBorder.setStroke(); box.lineWidth = 1; box.stroke()
            text.draw(with: NSRect(x: alertFrame.minX + 13, y: alertFrame.minY + 11, width: alertFrame.width - 26, height: 1000), options: [.usesLineFragmentOrigin])
        }
    }

    // MARK: Project filter

    /// Opens or closes the filter's menu under the button (left 12, top 48).
    // MARK: TareaPopover

    private(set) var detail: TaskDetailCard?
    private(set) var detailID: String?
    private var detailMonitor: Any?
    /// Descriptions read on demand, by task id, for the version they were read at.
    private var loadedNotes: [String: (version: String, text: String?)] = [:]
    private var askedNotes: Set<String> = []
    /// The view the card lives in: the screen holding the column, so it can sit beside it over the planner.
    var detailHost: NSView {
        var view: NSView = self
        while view !== window?.contentView, let parent = view.superview { view = parent }
        return view
    }

    /// Opens (or refreshes in place) the detail card of task `id` beside its row.
    public func showDetail(_ id: String) {
        guard let row = rows[id] else { closeDetail(); return }
        let loaded = loadedNotes[id].flatMap { $0.version == row.item.version ? $0 : nil }
        if row.item.notes == nil, loaded == nil, let onLoadNotes, askedNotes.insert(id + "@" + row.item.version).inserted { onLoadNotes(id) }
        let card = TaskDetailCard(item: row.item, children: row.children, state: row.state, active: row.active, project: row.project,
                                  today: today, calendar: calendar, style: style, notes: loaded?.text, switching: row.switching)
        card.onClose = { [weak self] in self?.closeDetail() }
        card.onEdit = { [weak self, weak row] in self?.closeDetail(); row?.beginEditing() }
        card.onStart = { [weak self, weak row] in self?.closeDetail(); row?.start() }
        card.onOpen = { [weak self] in self?.onOpen(id) }
        card.onDelete = { [weak self, weak row] in self?.closeDetail(); row?.perform(.delete) }
        card.onToggle = { [weak row] in row?.toggleComplete() }
        card.onToggleChild = { [weak self] child, done in done ? self?.onEdit(child, [.uncomplete]) : self?.onComplete(child) }
        detail?.removeFromSuperview()
        detail = card; detailID = id
        let host = detailHost
        host.addSubview(card)
        place(card, beside: row, in: host)
        if detailMonitor == nil {
            // A click anywhere else closes it and still does what it was for; a click on its own row toggles it there.
            detailMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                guard let self, let card = detail, event.window === card.window else { return event }
                let inCard = card.bounds.contains(card.convert(event.locationInWindow, from: nil))
                let inRow = detailID.flatMap { self.rows[$0] }.map { $0.bounds.contains($0.convert(event.locationInWindow, from: nil)) } ?? false
                if !inCard && !(inRow && event.type == .leftMouseDown) { closeDetail() }
                return event
            }
        }
    }
    /// Right of the column, level with the row (kept inside the host); over the column when the host has no room.
    func place(_ card: TaskDetailCard, beside row: TaskRowView, in host: NSView) {
        let rowRect = row.convert(row.bounds, to: host), column = convert(bounds, to: host)
        let hostHeight = host.bounds.height, height = card.frame.height
        // Tops measured from the host's top, whatever its flipping.
        let rowTop = host.isFlipped ? rowRect.minY : hostHeight - rowRect.maxY
        let anchor = rowTop + min(rowRect.height / 2, 28)
        let top = max(8, min(anchor - 40, hostHeight - height - 8))
        let roomRight = column.maxX + 10 + TaskDetailCard.width <= host.bounds.width - 8
        let x = roomRight ? column.maxX + 10 : max(8, column.maxX - TaskDetailCard.width - 8)
        card.frame = NSRect(x: x, y: host.isFlipped ? top : hostHeight - top - height, width: TaskDetailCard.width, height: height)
        card.arrowY = roomRight ? anchor - top : 0
    }
    /// While the list scrolls the card stays level with its row; once the row leaves the visible part of the list
    /// (under the header or past the bottom) the card closes instead of floating beside nothing.
    func followDetail() {
        guard let card = detail, let id = detailID, let row = rows[id], let host = card.superview else { return }
        let clip = scroll.contentView
        guard row.convert(row.bounds, to: clip).intersects(clip.bounds) else { closeDetail(); return }
        place(card, beside: row, in: host)
    }
    /// The description read for task `id` at `version`; an open card on it grows to show it.
    public func setNotes(_ text: String?, for id: String, version: String) {
        loadedNotes[id] = (version, text)
        if detailID == id, rows[id]?.item.version == version, text != nil { showDetail(id) }
    }

    public func closeDetail() {
        detail?.removeFromSuperview(); detail = nil; detailID = nil
        if let detailMonitor { NSEvent.removeMonitor(detailMonitor) }; detailMonitor = nil
    }

    public func toggleMenu() { projectMenu == nil ? openMenu() : closeMenu() }
    func openMenu() {
        guard projectsShown, projectMenu == nil else { return }
        let menu = TaskProjectMenu(style: style, projects: projects, counts: projectCounts, total: tabTotal)
        menu.frame.origin = NSPoint(x: 12, y: 48)
        menu.onChoose = { [weak self] row, adding in self?.choose(row, adding: adding) }
        catcher.frame = bounds; catcher.autoresizingMask = [.width, .height]
        addSubview(catcher); addSubview(menu)
        self.projectMenu = menu; filterButton.open = true
    }
    public func closeMenu() {
        projectMenu?.removeFromSuperview(); catcher.removeFromSuperview(); projectMenu = nil; filterButton.open = false
    }
    /// A menu row: a project alone (⌘: added or removed, the menu stays), every project, grouping or Ajustes.
    func choose(_ row: TaskProjectMenu.Row, adding: Bool) {
        switch row {
        case .all: closeMenu(); chooseFilter([])
        case let .project(name):
            if !adding { closeMenu() }
            chooseFilter(TaskProjects.toggled(projects.filter, name, adding: adding))
        case .group: closeMenu(); projects.grouped.toggle(); onGroupByProject(projects.grouped)
        case .settings: closeMenu(); onEditProjects()
        }
    }
    func chooseFilter(_ filter: Set<String>) {
        guard filter != projects.filter else { return }
        projects.filter = filter; onFilterProjects(filter)
    }
    /// N opens «+ Añadir tarea» from anywhere in the column (a focused row passes the key up).
    public override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .control, .option]).isEmpty, event.charactersIgnoringModifiers?.lowercased() == "n", showsAdd {
            beginAdding()
        } else { super.keyDown(with: event) }
    }
    public override func cancelOperation(_ sender: Any?) { if projectMenu != nil { closeMenu() } else { super.cancelOperation(sender) } }

    public override func accessibilityChildren() -> [Any]? {
        var children: [Any] = projectsShown ? [filterButton] : []
        if let projectMenu { children.append(projectMenu) }
        children += TaskTab.allCases.compactMap { tabButtons[$0] } as [Any]
        if let load {
            let element = NSAccessibilityElement.element(withRole: .staticText, frame: NSRect(x: 0, y: 0, width: 1, height: 1),
                                                         label: load.left + ", " + load.right, parent: self) as! NSAccessibilityElement
            children.append(element)
        }
        if let text = alertText {
            let element = NSAccessibilityElement.element(withRole: .staticText, frame: alertFrame, label: text.string, parent: self) as! NSAccessibilityElement
            children += [element, alertIgnore]
            if !showGap.isHidden { children.append(showGap) }
        }
        children.append(scroll)
        return children
    }
}

/// What the composition knows beyond the tasks: the block being worked on, notes for the meta line, the risk
/// notice and each day's load.
public struct TaskColumnContext: Equatable {
    /// The bandeja's order (folded «Más adelante» left out). The notch can only act on loaded tasks.
    public func agenda(_ items: [TaskItem], today: Date, calendar: Calendar, first: @escaping (TaskItem) -> Bool) -> [TaskItem] {
        TaskListing.unified(items: items, today: today, calendar: calendar, context: self, laterOpen: false, first: first)
            .sections.flatMap(\.items)
    }

    /// The task of the block in progress: «Ahora», «EN CURSO».
    public var activeID: String?
    /// The pending tasks of the block in progress, in its order: «En curso» on top of the bandeja.
    public var running: [String] = []
    /// The block in progress as «En curso» names it: «bloque de 14:00 a 15:00».
    public var runningLabel: String?
    /// Tasks waiting in a block that has not ended: they leave the bandeja until then.
    public var planned: Set<String> = []
    /// Own blocks not ended yet (today and tomorrow), in time order: «Añadir a un bloque ▸» on a row.
    public var blocks: [TaskBlockOption] = []
    /// Last part of a task's meta line, replacing the computed one («vence hoy · sin hueco»).
    public var notes: [String: String]
    public var alert: TaskAlert?
    /// Planned against free time, per day tab.
    public var capacities: [TaskTab: TaskCapacity]
    /// The day's list from outside (Gestor): «Hoy» on top of Ahora in its order; nil keeps the column as it was.
    public var today: TaskToday?
    /// A block's session is open: a row's ▶ makes that task the block's active one («Cambiar a esta tarea») instead of
    /// starting another session.
    public var switching: Bool
    public init(activeID: String? = nil, notes: [String: String] = [:], alert: TaskAlert? = nil,
                capacities: [TaskTab: TaskCapacity] = [:], today: TaskToday? = nil, switching: Bool = false) {
        self.activeID = activeID; self.notes = notes; self.alert = alert; self.capacities = capacities; self.today = today
        self.switching = switching
    }
}

/// «Hoy»: the tasks someone else chose for today, in priority order (shown split by the tasks' own priority). Read-only for the column: open tasks are listed
/// in this order (and nowhere else on Ahora), done ones go to «Hecho» as always.
public struct TaskToday: Equatable {
    public var carriedFrom: String?
    /// Task ids in priority order: loaded tasks' ids and the placeholders' ids.
    public var order: [String]
    /// Tasks of the list that are not loaded: drawn dimmed with their title, never dragged, completed or edited.
    public var missing: [TaskItem]
    /// The list's own estimate per task id, shown instead of the task's.
    public var estimates: [String: Int]
    public init(order: [String] = [], missing: [TaskItem] = [], estimates: [String: Int] = [:]) {
        self.order = order; self.missing = missing; self.estimates = estimates
    }
}

/// «Tarea en riesgo:» + text, with «Ignorar».
public struct TaskAlert: Equatable {
    public var title: String, text: String
    public var taskID: String?
    public var gap: DateInterval?
    public init(title: String, text: String, taskID: String? = nil, gap: DateInterval? = nil) {
        self.title = title; self.text = text; self.taskID = taskID; self.gap = gap
    }
}

final class TaskDocumentView: NSView {
    var style = TaskStyle()
    /// Title, top, project logo and whether the title takes the priority colour («Hoy · P1»).
    var sections: [(String, CGFloat, TaskProject?, Bool)] = [] { didSet { needsDisplay = true } }
    var empty: String?
    /// Where the empty text starts: under «+ Añadir tarea» when it shows.
    var emptyTop: CGFloat = 24
    /// A second, quieter line under `empty` («⌥Espacio para apuntar»).
    var emptyDetail: String?
    /// «N tareas de otros proyectos ocultas» and its frame (the «Ver todos» button sits at its right end).
    var hiddenNote: (String, NSRect)?
    override var isFlipped: Bool { true }
    static func titleRect(_ y: CGFloat, width: CGFloat) -> NSRect { NSRect(x: 16, y: y + 12, width: width - 32, height: 15) }
    override func draw(_ dirtyRect: NSRect) {
        for (title, y, project, urgent) in sections {
            var rect = Self.titleRect(y, width: bounds.width)
            if let project {
                // «Agrupar por proyecto»: 14 px logo, gap 6, the title in the text colour.
                project.draw(in: NSRect(x: rect.minX, y: rect.midY - 7, width: 14, height: 14), radius: 4)
                rect.origin.x += 20; rect.size.width -= 20
            }
            style.line(title, x: rect.minX, top: rect.minY, width: rect.width, height: rect.height, font: style.font(12, .medium),
                       color: urgent ? style.urgent : project == nil ? style.muted : style.foreground)
        }
        if let (text, rect) = hiddenNote {
            style.track.setFill(); NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: 1).fill()
            style.line(text, x: rect.minX, top: rect.minY + 13, width: rect.width - 70, height: 15, font: style.font(12), color: style.muted)
        }
        if let empty {
            style.draw(empty, in: NSRect(x: 16, y: emptyTop, width: bounds.width - 32, height: 17), font: style.font(12), color: style.muted, alignment: .center)
        }
        if let emptyDetail {
            style.draw(emptyDetail, in: detailRect(width: bounds.width), font: style.font(11), color: style.muted, alignment: .center)
        }
    }
    func detailRect(width: CGFloat) -> NSRect { NSRect(x: 16, y: emptyTop + 17 + 4, width: width - 32, height: 15) }
    override func isAccessibilityElement() -> Bool { false }
    /// Section titles and the empty message are read in place, between the rows.
    override func accessibilityChildren() -> [Any]? {
        func text(_ label: String, _ rect: NSRect) -> (CGFloat, Any) {
            let element = NSAccessibilityElement(); element.setAccessibilityRole(.staticText); element.setAccessibilityLabel(label)
            element.setAccessibilityParent(self); element.setAccessibilityFrameInParentSpace(rect)
            return (rect.minY, element)
        }
        var children = sections.map { text($0.0, Self.titleRect($0.1, width: bounds.width)) }
        if let empty { children.append(text(empty, NSRect(x: 16, y: emptyTop, width: bounds.width - 32, height: 17))) }
        if let emptyDetail { children.append(text(emptyDetail, detailRect(width: bounds.width))) }
        if let (label, rect) = hiddenNote { children.append(text(label, rect)) }
        children += subviews.filter { !$0.isHidden }.map { ($0.frame.minY, $0 as Any) }
        return children.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

/// The top of the scrolled list: a short fade from the column's surface and a faint hairline, shown in proportion to
/// the offset (nothing at rest). It takes no clicks and no pointer tracking.
final class TaskScrollEdge: NSView {
    static let height: CGFloat = 14
    var color: NSColor = .clear { didSet { if color != oldValue { needsDisplay = true } } }
    var line: NSColor = .clear { didSet { if line != oldValue { needsDisplay = true } } }
    var strength: CGFloat = 0 { didSet { if strength != oldValue { isHidden = strength == 0; needsDisplay = true } } }
    override var isFlipped: Bool { true }
    override init(frame: NSRect) { super.init(frame: frame); isHidden = true }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(colors: [color.withAlphaComponent(strength), color.withAlphaComponent(0)])?.draw(in: bounds, angle: 90)
        line.withAlphaComponent(line.alphaComponent * strength).setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}

/// A block a task can join from its row's menu: «Hoy 16:00 · Escribir memoria».
public struct TaskBlockOption: Equatable {
    public var id: String
    public var label: String
    public init(id: String, label: String) { self.id = id; self.label = label }
}

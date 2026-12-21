import AppKit
import CalendarDomain
import TasksDomain
import RoutinesDomain
import CaptureDomain
import CaptureUI

/// ⌘K inside the window and ⌥Space anywhere: one CapturePanel whose answers go through the same paths as the
/// window (task engine, routines, search).
extension DesktopOrganizer {
    func connectCapture() {
        screen.search.handler = { [weak self] in self?.openCapture() }
        capture.onCreateTask = { [weak self] in self?.createTask($0) }
        capture.onCreateBlock = { [weak self] in self?.createBlockFromCapture($0) }
        capture.onOpenResult = { [weak self] in self?.openResult($0) }
    }

    /// Capture destination id of an origin («todoist», «notion/<workspace>/<database>»).
    static func destinationID(_ origin: TaskOrigin) -> String {
        switch origin {
        case .todoist: "todoist"
        case .reminders: "reminders"
        case let .notion(workspace, database): "notion/" + workspace + "/" + database
        }
    }

    /// The project strip and «#»: Ángel's projects (Ajustes · Proyectos, in his order) and then the origins' own lists
    /// that belong to none, each with every list its open tasks live in (most tasks first): a Todoist project, or a
    /// Notion board with the task's own product value («Budky»). A project with no open task of a connected origin
    /// is left out, because there is nowhere known to write it.
    func captureTargets() -> (projects: [CaptureProject], targets: [String: [CaptureProject]]) {
        var counts: [String: [CaptureProject: Int]] = [:], order: [String] = []
        for item in tasks.items where !item.completed && item.parentID == nil && services.sources.contains(where: { $0.handles(item.origin) }) {
            let own = catalog.ownProject(item), key = ProjectCatalog.key(item)
            let name: String, place: String?
            var label = catalog.listName(key)
            switch item.origin {
            case .todoist:
                name = catalog.project(item) ?? ProjectCatalog.todoistProject(item.project)
                place = item.placeID?.split(separator: "/").first.map(String.init)
            case .notion:
                name = own ?? catalog.project(item) ?? item.project
                place = own != nil || catalog.project(item) == nil ? (item.project.isEmpty ? nil : item.project) : nil
                if let place { label += " · " + place }
            case .reminders:
                // New reminders always go to the «Deep Work» list.
                name = catalog.project(item) ?? item.project
                place = nil
            }
            guard !name.isEmpty else { continue }
            let target = CaptureProject(name: name, destination: CaptureDestination(id: Self.destinationID(item.origin), label: label), place: place)
            if counts[name] == nil { order.append(name) }
            counts[name, default: [:]][target, default: 0] += 1
        }
        let mine = catalog.settings.list.map(\.name).filter { counts[$0] != nil }
        let others = order.filter { !mine.contains($0) }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        var targets: [String: [CaptureProject]] = [:]
        for name in mine + others {
            targets[name] = (counts[name] ?? [:]).sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.destination.label < $1.key.destination.label }.map(\.key)
        }
        return ((mine + others).compactMap { targets[$0]?.first }, targets)
    }

    func captureProjects() -> [CaptureProject] { captureTargets().projects }

    /// Logos of the strip, by project name (the same files and icons as the column).
    func captureImages() -> [String: NSImage] {
        var images: [String: NSImage] = [:]
        for project in catalog.settings.list { images[project.name] = ProjectLogos.image(project, in: catalog.settings.list) }
        return images
    }

    /// Where a project's new tasks go: its origin; nil when no open task of a connected origin has that project.
    func destination(project: String?) -> OrganizerDestination? {
        guard let project else { return nil }
        return captureProjects().first { $0.name.compare(project, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            .flatMap { found in destination(id: found.destination.id) }
    }

    func destination(id: String) -> OrganizerDestination? {
        if let createIn = services.createIn, Self.destinationID(createIn.origin) == id { return createIn }
        return tasks.items.first { item in Self.destinationID(item.origin) == id && services.sources.contains { $0.handles(item.origin) } }
            .map { OrganizerDestination(origin: $0.origin, label: OrganizerText.source(origin: $0.origin)) }
    }

    func captureContext() -> CaptureContext {
        let destination = services.createIn.map { CaptureDestination(id: Self.destinationID($0.origin), label: $0.label) }
            ?? CaptureDestination(id: "", label: "Sin origen conectado")
        let (projects, targets) = captureTargets()
        return CaptureContext(now: now(), calendar: calendar, projects: projects, defaultDestination: destination, targets: targets)
    }

    /// Search rows: open tasks with their origin and project.
    func captureRows() -> [CaptureRow] {
        tasks.items.filter { !$0.completed }.map { item in
            CaptureRow(id: item.id, title: item.title, detail: [OrganizerText.source(item), item.project].filter { !$0.isEmpty }.joined(separator: " · "))
        }
    }

    /// Refreshes what the panel knows and shows it (only the installed app presents; fixtures record the call).
    func openCapture() {
        capture.projectImages = captureImages()
        capture.context = captureContext()
        capture.rows = captureRows()
        presentCapture(capture)
    }

    /// ⌘K «Crear tarea»: in the project's origin (or the default one) with its day and duration, one undo for all.
    func createTask(_ task: CaptureTask) {
        guard let destination = destination(id: task.destination.id) ?? services.createIn else {
            shell?.notify("Conecta Todoist, Notion o Recordatorios en Ajustes para crear tareas."); return
        }
        Task {
            let (result, steps, _) = await createTask(title: task.title, due: task.day.map { TaskDue(date: $0, time: task.time) },
                origin: destination.origin, minutes: task.durationMinutes, place: task.project?.place, priority: task.priority)
            render()
            if !Self.reached(result), case let .failed(reason) = result { shell?.notify(reason) }
            guard !steps.isEmpty else { return }
            offerUndo("Creada en " + (task.project.map { "\($0.name) · \(task.destination.label)" } ?? destination.label) + ".") { [weak self] in
                Task { await self?.undoUnits(steps) }
            }
        }
    }

    /// A new task in `origin`; its estimate follows in the next engine unit (the engine only writes tasks it
    /// knows). Both units are returned for undo, newest last, with the new task's id.
    /// The estimate and the priority follow in their own engine units, after the create.
    func createTask(title: String, due: TaskDue?, origin: TaskOrigin, minutes: Int?, place: String? = nil,
                    priority: Int? = nil) async -> (OrganizerWriteResult, [OrganizerUndoStep], String) {
        let create = TaskWrite(.create(title: title, due: due, origin: origin, parent: nil, place: place))
        var (result, steps) = await confirm(TaskWriteUnit(title: title, writes: [create]), source: OrganizerText.source(origin: origin))
        guard result == .applied else { return (result, steps, create.taskID) }
        var changes: [TaskChange] = []
        if let minutes { changes.append(.setEstimate(minutes)) }
        if let priority, (1...3).contains(priority) { changes.append(.setPriority(priority)) }
        for change in changes {
            guard let item = tasks.item(id: create.taskID) else { break }
            let (next, more) = await confirm(TaskWriteUnit(title: title, writes: [TaskWrite(change, taskID: item.id)]), item)
            result = next; steps += more
            guard next == .applied else { break }
        }
        return (result, steps, create.taskID)
    }

    /// Undoes engine units, newest first.
    func undoUnits(_ steps: [OrganizerUndoStep]) async {
        for case let .unit(id) in steps.reversed() { _ = await tasks.undo(unitID: id) }
        render()
    }

    /// ⌘K «Crear bloque»: creates a Google Calendar block directly without opening the editor modal.
    func createBlockFromCapture(_ block: CaptureBlock) {
        guard canPlan else { calendarSetup(); return }
        let targetDay = block.day.flatMap { RoutineDays.date($0, calendar) } ?? calendar.startOfDay(for: now())
        let start: Date, end: Date
        if block.allDay {
            start = calendar.startOfDay(for: targetDay)
            end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        } else if let time = block.time, let mins = OrganizerDeadlines.minutes(time),
                  let exact = calendar.date(bySettingHour: mins / 60, minute: mins % 60, second: 0, of: targetDay) {
            start = exact
            end = exact.addingTimeInterval(TimeInterval(max(5, block.durationMinutes) * 60))
        } else {
            let slot = nextFreeSlot(on: targetDay, durationMinutes: block.durationMinutes)
            start = slot.start; end = slot.end
        }
        var fields = CalendarEvent(calendarID: runtime.calendar.settings.destination, title: block.title,
                                   start: CalendarDates.text(start), end: CalendarDates.text(end))
        fields.allDay = block.allDay
        createNow(fields, kind: "deep", notice: "Bloque creado en Google Calendar.")
    }

    /// A search result: the window comes forward, the planner goes to the task's day and the column to its tab (a later day, Esperando or Algún día go to Todavía no).
    func openResult(_ row: CaptureRow) {
        showWindow()
        shell?.navigate(.calendar)
        guard let item = tasks.item(id: row.id) else { return }
        locateTask(item, followDate: true)
    }

    func locateTask(_ item: TaskItem, followDate: Bool) {
        let column = screen.column, planner = screen.planner
        if resultReturn == nil { resultReturn = (column.tab, mode, anchor, column.position, planner.position) }
        planner.closeDetail()
        let today = RoutineDays.key(now(), calendar)
        if let due = item.due?.date, let day = RoutineDays.date(due, calendar) {
            if followDate { anchor = day; mode = .day }
            column.select(due <= today ? .now : .later)
        } else { column.select(item.labels.contains(TaskLabels.someday) || item.labels.contains(TaskLabels.waiting) ? .later : .inbox) }
        render()
        if !column.reveal(item.id), let date = OrganizerDeadlines.due(item, calendar: calendar) { showSlot(date) }
    }

    func returnFromSearch() -> Bool {
        guard let saved = resultReturn else { return false }
        resultReturn = nil
        screen.column.clearResult()
        mode = saved.mode; anchor = saved.anchor; screen.column.select(saved.tab)
        render(); screen.layoutSubtreeIfNeeded()
        screen.column.position = saved.column; screen.planner.position = saved.planner
        return true
    }
}

import AppKit
import CalendarDomain
import TasksDomain
import RoutinesDomain
import CaptureDomain
import CaptureUI

/// The one capture field (⌥Space anywhere, ⌘K and «Nueva tarea» in the window): a task, a calendar block or a birthday,
/// through the same paths as the window (task engine, calendar, search).
extension DesktopOrganizer {
    /// What was being written when the app was closed.
    private var draftURL: URL { services.directory.appendingPathComponent("captura.json") }
    private func keepDraft(_ draft: CaptureDraft?) {
        guard let draft else { try? FileManager.default.removeItem(at: draftURL); return }
        do {
            try FileManager.default.createDirectory(at: services.directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(draft).write(to: draftURL, options: .atomic)
            draftFailed = false
        } catch { if !draftFailed { shell?.notify("Lo que escribes no se está guardando en el Mac: termina antes de cerrar Deep Work.") }; draftFailed = true }
    }
    /// Until the keychain answers there is nowhere to write: said there, over what is written.
    private func unready(_ intent: CaptureIntent) -> String? {
        switch intent {
        case let .createTask(task): guard destination(id: task.destination.id) == nil else { return nil }
        case .createBlock: guard !canPlan else { return nil }
        case .createBirthday: return nil
        case .none, .search: return nil
        }
        guard services.createIn == nil else { return nil }
        return tasks.waitsForOrigins ? "Aún se están abriendo tus listas: pulsa ↵ otra vez en un momento" : "Conecta un calendario, Todoist, Notion o Recordatorios en Ajustes para guardarlo"
    }

    func connectCapture() {
        if let data = try? Data(contentsOf: draftURL), let draft = try? JSONDecoder().decode(CaptureDraft.self, from: data) { capture.draft = draft }
        capture.onDraft = { [weak self] in self?.keepDraft($0) }
        connectSense()
        screen.column.onSpeak = services.listen == nil ? nil : { [weak self] in self?.openCapture(); self?.capture.listen() }
        capture.onListen = services.listen
        capture.unready = { [weak self] in self?.unready($0) }
        screen.column.onNewTask = { [weak self] in self?.openCapture() }
        screen.column.keepsDates = { [weak self] origin in self?.source(origin)?.keepsDates(origin) ?? true }
        screen.column.places = { [weak self] in self?.places(for: $0) ?? [] }
        capture.onCreateTask = { [weak self] in self?.createTask($0) }
        capture.onCreateBlock = { [weak self] in self?.createBlockFromCapture($0) }
        capture.onCreateBirthday = { [weak self] in self?.createBirthday($0) }
        capture.onBlocks = { [weak self] in self?.captureBlocks() ?? [] }
        capture.onOpenResult = { [weak self] in self?.openResult($0) }
        screen.column.onOpenLink = { [weak self] in self?.openLink($0) }
    }

    func source(_ origin: TaskOrigin) -> TaskSource? { services.sources.first { $0.handles(origin) } }
    /// An origin as the capture field knows it, with what it can keep of a task.
    private func captureDestination(_ origin: TaskOrigin, label: String) -> CaptureDestination {
        CaptureDestination(id: Self.destinationID(origin), label: label, keepsDates: source(origin)?.keepsDates(origin) ?? true, repeats: source(origin)?.repeats(origin) ?? false)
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
    /// Notion board with the task's own product value («Estudio»). A project with no open task of a connected origin
    /// is left out, because there is nowhere known to write it.
    func captureTargets() -> (projects: [CaptureProject], targets: [String: [CaptureProject]]) {
        var counts: [String: [CaptureProject: Int]] = [:], order: [String] = []
        for item in tasks.items where !item.completed && item.parentID == nil && source(item.origin) != nil {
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
            let target = CaptureProject(name: name, destination: captureDestination(item.origin, label: label), place: place)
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

    /// Logos of the strip, by project name (the same files and icons as the column).
    func captureImages() -> [String: NSImage] {
        var images: [String: NSImage] = [:]
        for project in catalog.settings.list { images[project.name] = ProjectLogos.image(project, in: catalog.settings.list) }
        return images
    }

    /// Where a project's new tasks go: its origin; nil when no open task of a connected origin has that project.
    func destination(project: String?) -> OrganizerDestination? {
        guard let project else { return nil }
        return captureTargets().projects.first { $0.name.compare(project, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            .flatMap { found in destination(id: found.destination.id) }
    }

    func destination(id: String) -> OrganizerDestination? {
        if let createIn = services.createIn, Self.destinationID(createIn.origin) == id { return createIn }
        return tasks.items.first { item in Self.destinationID(item.origin) == id && source(item.origin) != nil }
            .map { OrganizerDestination(origin: $0.origin, label: OrganizerText.source(origin: $0.origin)) }
    }

    func captureContext() -> CaptureContext {
        let destination = services.createIn.map { captureDestination($0.origin, label: $0.label) }
            ?? CaptureDestination(id: "", label: "Sin origen conectado")
        let (projects, targets) = captureTargets()
        var context = CaptureContext(now: now(), calendar: calendar, projects: projects, defaultDestination: destination, targets: targets)
        // Birthdays need Reminders: it is a destination only once access is granted.
        context.birthdays = services.destinations.contains { $0.origin == .reminders }
        return context
    }

    /// Search rows: open tasks with their origin and project.
    func captureRows() -> [CaptureRow] {
        tasks.items.filter { !$0.completed }.map { item in
            CaptureRow(id: item.id, title: item.title, detail: [OrganizerText.source(item), item.project].filter { !$0.isEmpty }.joined(separator: " · "), project: catalog.project(item) ?? item.project)
        }
    }

    /// The blocks and events a search looks through: the ones the calendar draws, from a month ago to three ahead. Google's own
    /// copy on this Mac holds those days, so nothing is asked for.
    func captureBlocks() -> [CaptureRow] {
        let now = now(), today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
        let query = runtime.calendar.events(in: CalendarRange(start: day(-30), end: day(90)))
        var reading = OrganizerReading()
        reading.events = Self.planned(query.status == "ready" ? query.events : googleCache, records: runtime.sessions.records()).0
        reading.kinds = Dictionary(reading.events.map { ($0.eventID, runtime.calendar.workKind($0)) }, uniquingKeysWith: { a, _ in a })
        // Apple's calendars repeat the event's id on each of its days, with no other name for the series.
        let series = Dictionary(reading.events.filter { !$0.seriesID.isEmpty }.map { ($0.eventID, $0.seriesID) }, uniquingKeysWith: { a, _ in a })
        return (OrganizerPlan.items(reading, now: now) + OrganizerPlan.allDayItems(reading)).map {
            CaptureRow(id: $0.id, title: $0.title, hours: DateInterval(start: $0.start, end: $0.end), series: series[$0.id] ?? $0.id)
        }
    }

    /// Refreshes what the panel knows and shows it (only the installed app presents; fixtures record the call).
    /// `searching`: with its «/» written.
    func openCapture(searching: Bool = false) {
        // Which app is in front is noted before the panel takes the keyboard; what it shows is read apart, and the field
        // never waits for it.
        let read = services.frontPage()
        captureOpening += 1
        let opening = captureOpening
        // Something half written keeps its own link.
        let started = capture.draft != nil
        if !started { capture.link = nil }
        if searching { capture.searchApart() }
        capture.projectImages = captureImages()
        capture.context = captureContext()
        capture.rows = captureRows()
        if searching { capture.search() }
        presentCapture(capture)
        // Taking the keyboard selects what is written: the cursor goes back after the «/».
        if searching { capture.search() }
        guard let read, !started else { return }
        Task { [weak self] in
            let link = await read()
            // Closed, saved or opened again meanwhile: it is not that one's.
            guard let self, opening == captureOpening else { return }
            capture.link = link
        }
    }

    /// «Abrir» on a row: a page or a message in its app, a file in the Finder.
    func openLink(_ id: String) {
        guard let link = tasks.item(id: id)?.link, let url = URL(string: link) else { return }
        if url.isFileURL, !FileManager.default.fileExists(atPath: url.path) { shell?.notify("«\(TaskLink.name(link))» ya no está donde estaba."); return }
        openURL(url)
    }

    /// In the project's origin (or the default one) with its day, one undo for all.
    func createTask(_ task: CaptureTask) {
        guard let destination = destination(id: task.destination.id) ?? services.createIn else {
            shell?.notify("Conecta Todoist, Notion o Recordatorios en Ajustes para crear tareas."); return
        }
        let step = shell?.holdUndo()
        let making = createTask(title: task.title, due: task.day.map { TaskDue(date: $0) },
            origin: destination.origin, minutes: nil, place: task.project?.place, priority: task.priority, link: task.link?.url, repeats: task.repeats)
        if composing != nil { addComposeTask(making.id) }
        Task {
            let (_, steps, id) = await making.value
            render()
            guard !steps.isEmpty, tasks.item(id: id) != nil else { shell?.dropUndo(step); return }
            offerUndo(Self.quoted(task.title) + " creada en " + (task.project.map { "\($0.name) · \(task.destination.label)" } ?? destination.label) + ".", place: step) { [weak self] in
                self?.undoUnits(steps)
            }
        }
    }

    /// A new task in `origin`; how long it lasts (only a block saved as a task has it) follows in the next engine unit (the engine only writes tasks it
    /// knows). Both units are returned for undo, newest last, with the new task's id.
    /// The length and the priority follow in their own engine units, after the create; with no connection they wait behind it. All of it is on disk when
    /// this returns.
    func createTask(title: String, due: TaskDue?, origin: TaskOrigin, minutes: Int?, place: String? = nil,
                    priority: Int? = nil, link: String? = nil, repeats: String? = nil) -> NewTask {
        let create = TaskWrite(.create(title: title, due: due, origin: origin, parent: nil, place: place, link: link, repeats: repeats))
        let made = TaskWriteUnit(title: title, writes: [create]), source = OrganizerText.source(origin: origin)
        var changes: [TaskChange] = []
        if let minutes { changes.append(.setEstimate(minutes)) }
        if let priority, (1...3).contains(priority) { changes.append(.setPriority(priority)) }
        let rest = changes.map { TaskWriteUnit(title: title, writes: [TaskWrite($0, taskID: create.taskID)], dependsOn: [made.id]) }
        tasks.keep([made] + rest)
        return NewTask(id: create.taskID, steps: ([made] + rest).map { .unit($0.id) }, sent: Task {
            var (result, steps) = await confirm(made, source: source), left = rest.map(\.id)
            // Refused: what was going behind it does not go.
            defer { tasks.forget(left) }
            // It is nowhere else to be seen: said with its name and kept until he reads it (`tellRefusals`).
            guard Self.reached(result) else {
                tasks.rememberRetry(made.id, priority: priority, minutes: minutes)
                tasks.watch([made.id])
                return (result, steps, create.taskID)
            }
            for unit in rest {
                left.removeAll { $0 == unit.id }
                let (next, more) = await confirm(unit, source: source)
                steps += more
                if result == .applied || !Self.reached(next) { result = next }
                // «Sin su duración» is said with what was made.
                guard Self.reached(next) else { if case .setPriority = unit.writes[0].change { tasks.watch([unit.id]) }; break }
            }
            return (result, steps, create.taskID)
        })
    }

    /// Undoes engine units, newest first. The oldest made the task: with it gone, what a later one could not take back (a
    /// length its list does not keep) no longer matters.
    /// On disk and off the screen when this returns.
    @discardableResult func undoUnits(_ steps: [OrganizerUndoStep]) -> Task<Void, Never> {
        for case let .unit(id) in steps { tasks.keep(undo: id) }
        render()
        return Task {
            var last: TaskUnitStatus?
            for case let .unit(id) in steps.reversed() { last = await tasks.undo(unitID: id)?.status }
            // Refused in the meantime: there is nothing of it.
            if let last, ![.undone, .undoing, .failed, .expired].contains(last) { shell?.forgetUndo(); shell?.notify(Self.undoRefusal(last)) }
            render()
        }
    }

    /// What carries an hour goes to Google Calendar. When it cannot (no calendar connected, or it refuses), it is kept as a
    /// task with its day and hour, and it is said: nothing typed is lost.
    func createBlockFromCapture(_ block: CaptureBlock) {
        guard let day = RoutineDays.date(block.day, calendar), let minutes = OrganizerDeadlines.minutes(block.time),
              let start = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) else { return }
        let link = block.link?.url
        if canPlan {
            var fields = CalendarEvent(calendarID: runtime.calendar.settings.destination, title: block.title, start: CalendarDates.text(start),
                                       end: CalendarDates.text(start.addingTimeInterval(TimeInterval(block.durationMinutes * 60))))
            fields.notes = link ?? ""
            // A video call in its notes would make the block somebody's meeting, which is not measured.
            let isCall = !OrganizerPlan.isFocus(fields)
            if isCall { fields.notes = "" }
            if createNow(fields, kind: "deep", notice: "Bloque creado en Google Calendar." + (isCall ? " El enlace de la videollamada no se ha guardado." : "")) { return }
        }
        guard let destination = services.createIn else { calendarSetup(); return }
        create(block.title, due: TaskDue(date: block.day, time: block.time), in: destination, link: link, notice: "Sin calendario: guardada como tarea en \(destination.label).")
    }

    /// A yearly reminder in the «Deep Work» list of Apple Reminders, so it reaches the iPhone too.
    func createBirthday(_ birthday: CaptureBirthday) {
        create(birthday.title, due: TaskDue(date: birthday.day), in: Self.remindersDestination, place: TaskRepeat.yearly, notice: "Te lo recordaré cada año.")
    }

    private func create(_ title: String, due: TaskDue, in destination: OrganizerDestination, place: String? = nil, link: String? = nil, notice: String) {
        let step = shell?.holdUndo(), making = createTask(title: title, due: due, origin: destination.origin, minutes: nil, place: place, link: link)
        Task {
            let (result, steps, _) = await making.value
            render()
            if case .failed = result { shell?.dropUndo(step); return }
            offerUndo(notice, place: step) { [weak self] in self?.undoUnits(steps) }
        }
    }

    /// A search result: the window comes forward, the planner goes to the task's day and the column to its row.
    func openResult(_ row: CaptureRow) {
        showWindow()
        if let hours = row.hours { locateBlock(row.id, hours.start); return }
        render()
        guard let item = tasks.item(id: row.id) else { return }
        locateTask(item, followDate: true)
    }

    /// The day of a block or event, with it in sight and chosen.
    private func locateBlock(_ id: String, _ start: Date) {
        let column = screen.column, planner = screen.planner
        if resultReturn == nil { resultReturn = (mode, anchor, column.position, planner.position) }
        column.clearResult(); planner.closeDetail()
        showSlot(start)
        if event(id)?.allDay == true { planner.scrollToOpening() }
        planner.reveal(id)
    }

    func locateTask(_ item: TaskItem, followDate: Bool) {
        let column = screen.column, planner = screen.planner
        if resultReturn == nil { resultReturn = (mode, anchor, column.position, planner.position) }
        planner.closeDetail()
        if followDate, let day = item.due.flatMap({ RoutineDays.date($0.date, calendar) }) { anchor = day; mode = .day }
        board = false
        render()
        if !column.reveal(item.id), let date = OrganizerDeadlines.due(item, calendar: calendar) { showSlot(date) }
    }

    func returnFromSearch() -> Bool {
        guard let saved = resultReturn else { return false }
        resultReturn = nil
        screen.column.clearResult()
        mode = saved.mode; anchor = saved.anchor
        render(); screen.layoutSubtreeIfNeeded()
        screen.column.position = saved.column; screen.planner.position = saved.planner
        return true
    }
}

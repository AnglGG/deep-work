import AppKit
import CalendarDomain
import DayDomain
import TasksDomain
import TasksUI
import RoutinesDomain
import PlannerUI
import MotionSystem

/// Blocks like Google Calendar (BloquePopover, BloqueEditor, BloqueGestos): the planner's card, editor, shortcuts,
/// copy/paste, delete with «Deshacer» and the repeat dialog, written through the calendar runtime
/// (`create(_:)`, `update(_:to:scope:)`, `remove(_:scope:)`). Only own events are written.
extension DesktopOrganizer {
    func connectBlocks() {
        let planner = screen.planner
        planner.detail = { [weak self] id in self?.blockDetail(id) }
        planner.onCreateBlock = { [weak self] start, end, title, more in
            guard let self else { return }
            if more { openEditor(newDraft(start: start, end: end, title: title)) } else { createTitled(title, start: start, end: end) }
        }
        planner.onComposeSpan = { [weak self] start, end in self?.composeSpan(start: start, end: end) }
        planner.onQuickCreate = { [weak self] in self?.quickCreateBlock() }
        planner.taskTransfer = { [weak self] in self?.taskTransfer($0) }
        planner.onEdit = { [weak self] id in self?.editBlock(id) }
        planner.onDuplicate = { [weak self] id in self?.duplicateBlock(id) }
        planner.onCopy = { [weak self] id in self?.blockClipboard = self?.event(id) }
        planner.canPaste = { [weak self] in self?.blockClipboard != nil }
        planner.onPaste = { [weak self] time in self?.pasteBlock(at: time) }
        planner.onDelete = { [weak self] id in self?.deleteBlock(id) }
        planner.onColor = { [weak self] id, color in self?.recolorBlock(id, color) }
        planner.onCopyMove = { [weak self] id, start, end in
            guard let self, let event = event(id) else { return }
            copy(event, start: start, end: end, notice: "Copia creada en Google Calendar.")
        }
        planner.onJoinMeet = { [weak self] url in URL(string: url).map { self?.openURL($0) } }
        planner.onFirstBlock = { [weak self] in self?.quickCreateBlock() }
        planner.onOpenTask = { [weak self] id in
            guard let self, let item = tasks.item(id: id) else { return }
            locateTask(item, followDate: false)
        }
    }
    /// While the editor is open its keys never reach the planner (esc closes it, ⌘↵ saves).
    func connectKeys() {
        // The calendar: ↑ ↓, ↵ and C work as the window opens, and ⇥ goes from it to the date.
        shell?.view.firstFocus = { [weak self] in self?.screen.planner.firstFocus }
        shell?.view.onNotice = { [weak self] top in self?.screen.column.covered = max(0, top - OrganizerScreen.bottom) }
        shell?.view.keyFirst = { [weak self] event in
            guard let self else { return false }
            if let editor = screen.blockEditor { return editor.handleKey(event) }
            if composing != nil, event.type == .keyDown {
                let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
                if flags == .command, event.keyCode == 36 || event.keyCode == 76 { commitComposing(); return true }
                if flags == .command, (event.charactersIgnoringModifiers ?? "").lowercased() == "e" { openComposeInEditor(); return true }
                if flags == .option || flags == [.option, .shift], event.keyCode == 126 || event.keyCode == 125 {
                    stepComposeDuration(step: event.keyCode == 125 ? 1 : -1, overlap: flags.contains(.shift)); return true
                }
                if event.keyCode == 53, !(screen.window?.firstResponder is NSTextView) { cancelComposing(); return true }
            }
            if event.type == .keyDown, !event.isARepeat,
               event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
               event.charactersIgnoringModifiers?.lowercased() == "n",
               !(screen.window?.firstResponder is NSTextView) {
                quickCreateBlock(); return true
            }
            if let move = navigation(for: event) { move(); return true }
            if screen.planner.handleKey(event) { return true }
            guard event.type == .keyDown, event.keyCode == 53, resultReturn != nil,
                  !(screen.window?.firstResponder is NSTextView), !(screen.window?.firstResponder is TaskRowView) else { return false }
            return returnFromSearch()
        }
    }

    func event(_ id: String) -> CalendarEvent? { reading.events.first { $0.eventID == id } }

    // MARK: BloquePopover

    static func whenText(_ start: Date, _ end: Date, allDay: Bool, calendar: Calendar) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE, d 'de' MMMM"
        let day = formatter.string(from: start).capitalizedFirstLetter
        if allDay {
            guard let last = calendar.date(byAdding: .day, value: -1, to: end), last > start else { return day + " · Todo el día" }
            formatter.dateFormat = calendar.isDate(start, equalTo: last, toGranularity: .month) ? "EEEE d" : "EEEE d 'de' MMMM"
            let first = formatter.string(from: start).capitalizedFirstLetter; formatter.dateFormat = "EEEE d 'de' MMMM"
            return first + " a " + formatter.string(from: last)
        }
        formatter.dateFormat = "H:mm"
        return day + " · " + formatter.string(from: start) + " – " + formatter.string(from: end)
    }
    func blockDetail(_ id: String) -> PlannerBlockDetail? {
        guard let event = event(id), let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return nil }
        let kind = reading.kinds[event.eventID] ?? "deep", block = OrganizerPlan.isBlock(event, kind: kind)
        let base = block ? Self.sky(start, calendar) : Theme.event
        let repeats = event.recurrent ? (PlannerRepeat(rules: event.recurrence)?.describe(start, calendar) ?? "Se repite") : nil
        let guests = event.attendees.map { guest -> PlannerBlockDetail.Guest in
            let name = guest.name.isEmpty ? guest.email : guest.name
            let mark = guest.status == "accepted" ? "✓" : guest.status == "declined" ? "✕" : "?"
            return .init(initials: Self.initials(name), name: name, role: guest.organizer ? "· organizador" : "", mark: mark, accepted: guest.status == "accepted")
        }
        let yes = event.attendees.filter { $0.status == "accepted" }.count, no = event.attendees.filter { $0.status == "declined" }.count
        let pending = event.attendees.count - yes - no
        let summary = [yes > 0 ? "\(yes) sí" : nil, no > 0 ? "\(no) no" : nil, pending > 0 ? "\(pending) pendiente\(pending == 1 ? "" : "s")" : nil].compactMap { $0 }
        let named = event.calendarTitle.isEmpty ? runtime.calendar.calendars.first { $0.id == event.calendarID }?.title ?? "" : event.calendarTitle
        let source = named.isEmpty ? "Google" : "Google · " + named
        let done = screen.planner.state.items.first { $0.id == id }
        var detail = PlannerBlockDetail(id: id, title: event.title.isEmpty ? "(Sin título)" : event.title,
            when: Self.whenText(start, end, allDay: event.allDay, calendar: calendar), repeats: repeats,
            color: Theme.googleColor(event.colorID) ?? base, meetURL: event.meetURL.isEmpty ? nil : event.meetURL,
            guestsTitle: guests.isEmpty ? nil : "\(guests.count) invitado\(guests.count == 1 ? "" : "s")",
            guestsSummary: summary.isEmpty ? nil : summary.joined(separator: " · "), guests: guests,
            notes: Self.notesWithoutDoneTasks(event.notes).nilIfEmpty,
            task: OrganizerPlan.taskID(url: event.url).flatMap(linkedTask), calendar: done?.syncLabel ?? source,
            reminder: event.reminderMinutes.map { $0 == 0 ? "aviso al empezar" : "aviso \(OrganizerText.duration($0)) antes" },
            editable: event.ownedEditable && !event.isSegment && reading.worked[id] == nil && !reading.stale)
        // Its list is Deep Work's own: tasks can still join or leave the block under way (or worked), even when the
        // event's fields are read-only because Google holds the worked stretch.
        detail.listEditable = event.ownedEditable && !event.isSegment && !reading.stale
        // The block under way: its rows offer «Cambiar a esta tarea».
        detail.running = runningBlock?.eventID == id
        // Switching while paused resumes the session: the action says so, as the notch's does.
        if openSession?.phase == "paused" { detail.switchTitle = "Reanudar y cambiar" }
        detail.canRetryMove = detail.editable && done?.writeStatus == .failed && retryMoves[id]?.original == event
        detail.blockTasks = focusRows(id, blockTaskRows(id)); detail.closable = start <= now()
        detail.place = event.location.nilIfEmpty
        // One list: the linked task is a row of it, not a card of its own as well.
        if detail.blockTasks.contains(where: { $0.id == detail.task?.id }) { detail.task = nil }
        detail.doneTasks = Self.doneTasks(event.notes).map { linkedTask($0.id) ?? .init(id: $0.id, title: $0.title, subtitle: "", logo: nil) }
        return detail
    }
    /// The block's own colour: the sky at its hour.
    static func sky(_ date: Date, _ calendar: Calendar) -> NSColor {
        let color = DayColor.at(date, calendar: calendar)
        return NSColor(srgbRed: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: 1)
    }
    static func initials(_ name: String) -> String {
        name.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "@" }).prefix(2).map { String($0.prefix(1)).uppercased() }.joined()
    }
    /// The task card: logo of its project, «Universidad · Notion · 2 h».
    func linkedTask(_ id: String) -> PlannerBlockDetail.Task? {
        guard let item = tasks.item(id: id) else { return nil }
        let project = catalog.project(item) ?? (item.project.isEmpty ? nil : item.project)
        let logo = project.flatMap { name in catalog.settings.list.first { $0.name == name } }.flatMap { ProjectLogos.image($0, in: catalog.settings.list) }
        return .init(id: id, title: item.title, subtitle: OrganizerText.place(item, project: catalog.project(item)), logo: logo)
    }
    func openTask(_ id: String) {
        guard let item = tasks.item(id: id) ?? tasks.freeItem(id: id) else { return }
        if let url = URL(string: item.url), !item.url.isEmpty { openURL(url) }
    }

    // MARK: BloqueEditor

    var calendarChoices: [PlannerBlockDraft.CalendarChoice] {
        let options = runtime.calendar.calendars.filter(\.writable)
        let list = options.isEmpty ? [CalendarOption(id: runtime.calendar.settings.destination, title: "Calendario", source: "Google")] : options
        return list.map { .init(id: $0.id, title: $0.title, source: $0.source.isEmpty ? "Google" : $0.source, color: Theme.accent) }
    }
    func newDraft(start: Date, end: Date, title: String) -> PlannerBlockDraft {
        PlannerBlockDraft(title: title, start: start, end: end, calendarID: runtime.calendar.settings.destination, calendars: calendarChoices)
    }
    func draft(_ event: CalendarEvent) -> PlannerBlockDraft? {
        guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return nil }
        let taskIDs = checklist(event)
        let blockTaskList = taskIDs.compactMap(linkedTask)
        let primary = OrganizerPlan.taskID(url: event.url).flatMap(linkedTask) ?? blockTaskList.first
        let title = event.title == automaticBlockName(for: taskIDs) ? "" : event.title
        return PlannerBlockDraft(id: event.eventID, title: title, start: start, end: end, allDay: event.allDay, recurrence: event.recurrence,
            calendarID: event.calendarID, calendars: calendarChoices, meetURL: event.meetURL, addMeet: event.addMeet,
            task: primary, tasks: blockTaskList, notes: event.notes,
            deep: runtime.calendar.workKind(event) != "shallow", reminderMinutes: event.reminderMinutes)
    }
    func editBlock(_ id: String) {
        guard !reading.stale, !refusesWorked(id), let event = event(id), event.ownedEditable, let draft = draft(event) else { return }
        openEditor(draft, of: event)
    }
    /// `seen`: the event as it was when he began to change it. `written`: the draft is already his work, not what the block had.
    func openEditor(_ draft: PlannerBlockDraft, of seen: CalendarEvent? = nil, written: Bool = false) {
        takeUpDraft(opening: true); guard written || screen.blockEditor == nil else { return }
        editing = seen.map { ($0, nil, []) }
        // Its place may not be known yet, just opened: it does not change by itself.
        var places = blockDestinations(); if written, !places.contains(draft.destination) { places.append(draft.destination) }
        let editor = PlannerBlockEditor(draft, calendar: calendar, destinations: places)
        editor.usualCalendarID = runtime.calendar.settings.destination
        editor.autoTitle = { [weak self] list in self?.automaticBlockName(for: list.map(\.id)) ?? BlockName.fallback }
        editor.taskChoices = blockTaskChoices(except: seen?.eventID)
        editor.onCancel = { [weak self] in self?.closeEditor() }
        editor.onSave = { [weak self] draft in self?.saveDraft(draft) }
        editor.today = now()
        editorFile.opened = written ? nil : EditorDraft(editor.written, of: seen)
        editor.onWrite = { [weak self] in self?.keepDraft($0, of: seen) }
        if written { keepDraft(editor.written, of: seen) }
        screen.blockEditor = editor
    }
    /// Double-click or drag on free time on the grid: opens multi-task composition in day mode (with focus on the
    /// title field) or the full block editor in week mode.
    func composeSpan(start: Date, end: Date) {
        guard screen.blockEditor == nil else { return }
        guard canPlan else { calendarSetup(); return }
        if mode == .week { openEditor(newDraft(start: start, end: end, title: "")); return }
        startComposing(start: start, end: end, limit: composeLimit(from: start), starts: currentSlot(start), focusTitle: true)
    }
    /// Opens block composition on the first free gap of the visible day (⌘N, `c`, or «+ Crear un bloque»), or the
    /// full editor in week view. If today has no free time left, offers «Hoy no queda hueco.» [Ver mañana].
    func quickCreateBlock() {
        guard screen.blockEditor == nil else { return }
        guard canPlan else { calendarSetup(); return }
        if mode == .week {
            let slot = nextFreeSlot(on: anchor, durationMinutes: 60, shorter: true)
            openEditor(newDraft(start: slot.start, end: slot.end, title: "")); return
        }
        let targetDay = calendar.startOfDay(for: max(anchor, calendar.startOfDay(for: now())))
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: targetDay) ?? targetDay.addingTimeInterval(86400)
        let gaps = screen.planner.state.gaps(from: targetDay, to: dayEnd)
        guard let gap = gaps.first else {
            shell?.offer("Hoy no queda hueco.", button: "Ver mañana") { [weak self] in self?.screen.planner.step(1) }
            return
        }
        startComposing(in: gap, focusTitle: true)
    }
    /// The first free time of `day` that holds at least 15 minutes, `durationMinutes` long or up to where it ends (the
    /// same rule as a drop's block), from the next quarter; with none, the usual suggestion.
    /// `shorter`: ⌘N may take a gap shorter than asked (15 minutes or more); a capture that names its length
    /// («90 min») needs the whole of it. With no such gap in working hours, the rest of the day is searched before the
    /// usual suggestion.
    func nextFreeSlot(on day: Date, durationMinutes: Int, shorter: Bool = false) -> DateInterval {
        let duration = TimeInterval(max(15, durationMinutes) * 60)
        let targetDay = calendar.startOfDay(for: max(day, calendar.startOfDay(for: now())))
        let items = calendar.isDate(targetDay, inSameDayAs: now())
            ? todayItems(now())
            : OrganizerPlan.items(read(visibleRange(mode: .day, anchor: targetDay)), now: now())
        let need = shorter ? 15 * 60 : duration
        let midnight = calendar.date(byAdding: .day, value: 1, to: targetDay) ?? targetDay.addingTimeInterval(86400)
        let working = OrganizerFreeSlots.gaps(items: items, day: targetDay, now: now(), calendar: calendar, minimum: need)
        let evening = OrganizerFreeSlots.gaps(items: items, day: targetDay, now: now(), calendar: calendar, minimum: need,
                                              workEnd: midnight)
        for gap in working + evening {
            let snapped = Date(timeIntervalSince1970: ceil(gap.start.timeIntervalSince1970 / 900) * 900)
            let start = gap.end.timeIntervalSince(snapped) >= need ? snapped : gap.start
            let end = min(start.addingTimeInterval(duration), gap.end)
            if end.timeIntervalSince(start) >= need { return DateInterval(start: start, end: end) }
        }
        let fallback = suggestedStart(targetDay)
        return DateInterval(start: fallback, end: fallback.addingTimeInterval(duration))
    }
    /// A later drag may be pending before the previous request returns.
    func settleWrite(_ id: String, token: UUID, error: Error?) {
        guard blockWrites[id]?.token == token else { return }
        blockWrites[id] = (token, error == nil ? .saved : .failed)
        guard error == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, blockWrites[id]?.token == token else { return }
            blockWrites.removeValue(forKey: id); render()
        }
    }

    static func firstAction(_ status: String) -> String? {
        switch status {
        case "ready": "+ Crear un bloque"
        case "loading": nil
        case "signin": "Reconectar Google para crear bloques"
        default: "Configurar Google Calendar para crear bloques"
        }
    }

    private func suggestedStart(_ day: Date) -> Date {
        let current = now()
        let base = max(day, current)
        let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: base) ?? base
        return max(morning, Date(timeIntervalSince1970: ceil(current.timeIntervalSince1970 / 900) * 900))
    }

    /// New blocks can be planned with Google ready, or while it asks to sign in again (its last copy on screen and a
    /// destination already set): the block shows at once and waits on disk until Google takes it again.
    var canPlan: Bool { calendarQuery.status == "ready" || (reading.stale && !runtime.calendar.settings.destination.isEmpty) }

    /// A block written while Google asks to sign in: the planner reads the last copy kept, so the block joins it.
    func keepShown(_ event: CalendarEvent) {
        guard reading.stale, !googleCache.contains(where: { $0.eventID == event.eventID }) else { return }
        googleCache.append(event)
    }

    func calendarSetup() {
        if calendarQuery.status == "signin" { screen.reconnectOpen = true }
        // Nothing to set: it ends when macOS answers.
        else if calendarQuery.gap == .silent, let why = calendarQuery.outdated { shell?.notify("Ahora no se puede poner un bloque: \(why).", expiresAfter: 8) }
        else { screen.onSettings() }
    }

    func planTask(_ id: String) {
        guard let task = tasks.item(id: id), !task.completed, screen.blockEditor == nil else { return }
        guard canPlan else { calendarSetup(); return }
        let targetDay = task.due.flatMap { RoutineDays.date($0.date, calendar) } ?? anchor
        let slot = nextFreeSlot(on: targetDay, durationMinutes: OrganizerDrop.blockMinutes)
        if mode == .week {
            var draft = newDraft(start: slot.start, end: slot.end, title: "")
            if let linked = linkedTask(id) { draft.tasks = [linked]; draft.task = linked }
            planReturnID = id
            openEditor(draft); return
        }
        if !calendar.isDate(anchor, inSameDayAs: slot.start) {
            anchor = calendar.startOfDay(for: slot.start); render()
        }
        startComposing(start: slot.start, end: slot.end, limit: composeLimit(from: slot.start), tasks: [id], starts: currentSlot(slot.start))
    }
    func closeEditor() {
        let id = screen.blockEditor?.draft.id
        screen.blockEditor?.onWrite = { _ in }; forgetDraft()
        screen.blockEditor = nil; editing = nil
        if let id = planReturnID { planReturnID = nil; screen.column.focusRow(id) } else if id != nil { screen.planner.takeKeyboard(id) }
    }
    /// The draft as Google fields over `base` (the event itself, or a new one in the chosen calendar). What the editor does
    /// not show (guests, place, colour) is written as `base` has it.
    func fields(_ draft: PlannerBlockDraft, over base: CalendarEvent?) -> CalendarEvent {
        var fields = base ?? CalendarEvent(calendarID: draft.calendarID, title: draft.title, start: "", end: "")
        fields.calendarID = draft.calendarID; fields.title = draft.title
        fields.start = CalendarDates.text(draft.start); fields.end = CalendarDates.text(draft.end); fields.allDay = draft.allDay
        fields.recurrence = draft.recurrence; fields.notes = draft.notes; fields.reminderMinutes = draft.reminderMinutes
        fields.addMeet = draft.addMeet && draft.meetURL.isEmpty; fields.meetURL = draft.meetURL
        // The editor does not show the guests: they stay as they are, and the block counts as shared from here on, not when Google
        // answers: nothing moves it meanwhile.
        fields.hasOtherAttendees = fields.hasOtherAttendees || fields.attendees.contains { !$0.isSelf }
        let linked = base.flatMap { OrganizerPlan.taskID(url: $0.url) }
        if draft.task?.id != linked { fields.url = draft.task.map { OrganizerPlan.blockURL(taskID: $0.id) } ?? "" }
        return fields
    }
    /// Where a new block can go (Editores relajados): Google, and each connected task origin as a task with its day and
    /// time. Deep Work's own blocks do not exist yet.
    func blockDestinations() -> [String] {
        var shown = ["google"]
        if destination(id: "todoist") != nil { shown.append("todoist") }
        if notionDestination() != nil { shown.append("notion") }
        return shown
    }
    func notionDestination() -> OrganizerDestination? {
        if let createIn = services.createIn, case .notion = createIn.origin { return createIn }
        return tasks.items.first { item in
            if case .notion = item.origin { return services.sources.contains { $0.handles(item.origin) } } else { return false }
        }.flatMap { destination(id: Self.destinationID($0.origin)) }
    }
    /// A new block saved in Todoist or Notion: a task on its day at its time, with its length as the estimate.
    func saveBlockAsTask(_ draft: PlannerBlockDraft) {
        let target = draft.destination == "notion" ? notionDestination() : destination(id: "todoist")
        guard let target else { shell?.notify("Conecta \(draft.destination == "notion" ? "Notion" : "Todoist") para guardar ahí."); return }
        let day = RoutineDays.key(draft.start, calendar)
        let parts = calendar.dateComponents([.hour, .minute], from: draft.start)
        let time = draft.allDay ? nil : String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        let minutes = draft.allDay ? nil : max(5, Int(draft.end.timeIntervalSince(draft.start) / 60))
        let place = shell?.holdUndo(), making = createTask(title: draft.title, due: TaskDue(date: day, time: time), origin: target.origin, minutes: minutes)
        closeEditor()
        Task {
            let (result, steps, id) = await making.value
            render()
            guard !steps.isEmpty, tasks.item(id: id) != nil else { shell?.dropUndo(place); return }
            // Made, though its list did not take the length: it is what ⌘Z takes back now.
            offerUndo("\(Self.quoted(draft.title)) guardado en \(target.label) como tarea\(Self.reached(result) ? "" : ", sin su duración").", place: place) { [weak self] in self?.undoUnits(steps) }
        }
    }
    func saveDraft(_ draft: PlannerBlockDraft) {
        let taskIDs = (draft.tasks.isEmpty ? (draft.task.map { [$0] } ?? []) : draft.tasks).map(\.id)
        if draft.id.isEmpty, draft.destination != "google", taskIDs.isEmpty { saveBlockAsTask(draft); return }
        var draft = draft
        if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            draft.title = automaticBlockName(for: taskIDs)
        }
        guard !draft.id.isEmpty else {
            // One Google refused goes with what it carried (`unmade`); its guests are written to with his yes only.
            let made = fields(draft, over: editing?.seen), told = made.guestsTold(over: nil)
            func make(_ made: CalendarEvent) { if createNow(made, kind: draft.deep ? "deep" : "shallow", notice: "Bloque creado en Google Calendar.", tasks: taskIDs) { closeEditor() } }
            guard told > 0 else { make(made); return }
            screen.planner.askScope(verb: "Guardar", title: made.title, repeats: false, note: Self.told(told, made.guestsListed), button: "Guardar y avisar", writes: [.this]) { yes in
                guard yes != nil else { return }
                var agreed = made; agreed.tellsGuests = true; make(agreed)
            }
            return
        }
        // Moved to a day that is not on screen, or not read yet: the weeks around are looked at. Not there either, what he wrote stays.
        if known(draft.id) == nil, let start = (editing?.seen.start).flatMap(CalendarDates.parse) { _ = read(DateInterval(start: start.addingTimeInterval(-21 * 86400), duration: 42 * 86400)) }
        guard let now = known(draft.id) else { shell?.notify("No encuentro este bloque: puede que lo hayan movido a otro día o borrado. Lo que has escrito sigue aquí."); return }
        guard kindChangeAllowed(draft, of: now) else { return }
        // Only what he changed is his: what was changed elsewhere with the editor open stays, and so does who came.
        let seen = editing?.seen.eventID == draft.id ? editing!.seen : now, (changed, clash) = now.taking(fields(draft, over: seen), over: seen)
        // Both changed the same: the editor stays with his, and saving again is his word.
        func clashed(_ now: CalendarEvent, _ what: [String]) {
            editing = (seen, now, what); render()
            shell?.notify("Mientras lo editabas ha cambiado fuera: \(what.formatted(.list(type: .and).locale(Locale(identifier: "es_ES")))). Guarda otra vez para dejar lo tuyo.")
        }
        // Only over what he has been told of.
        if !clash.isEmpty, editing?.now != now || !Set(clash).isSubset(of: editing?.told ?? []) { clashed(now, clash); return }
        if runningBlock?.eventID == now.eventID { stillHere() }
        withScope(now, verb: "Guardar", to: changed, clashed: clashed) { [weak self] scope, event, changed in
            guard let self else { return }
            let place = shell?.holdUndo()
            do {
                var replanned: (() -> Void)?, ticket: CalendarUndoTicket?, undone = false
                // Both single occurrences and series updates go to Google off the main thread.
                let token = UUID()
                let bgDone: (Error?) -> Void = { [weak self] error in
                    guard let self else { return }
                    // Also with another change behind it: what each one said is only in it.
                    let kept = error != nil && givenBack(event.eventID)
                    guard blockWrites[event.eventID]?.token == token else { if error != nil { dropUndo(place); render() }; return }
                    settleWrite(event.eventID, token: token, error: error)
                    if let error {
                        dropUndo(place); replanned?()
                        // Closed by now: what he wrote is not lost with it.
                        render()
                        if kept { return }
                        if screen.blockEditor == nil {
                            shell?.offer(error.localizedDescription, button: "Volver a lo que escribí") { [weak self] in
                                guard let self, screen.blockEditor == nil else { return }
                                openEditor(draft, of: seen)
                            }
                        } else { shell?.notify(error.localizedDescription) }
                        return
                    }
                    render()
                    if undone { return }
                    if scope == .this, let ticket, ticket.isUseful {
                        offerUndo("Guardado en Google Calendar.", place: place, telling: telling(ticket)) { [weak self] in try self?.undoCalendar(ticket); replanned?(); self?.render() }
                    } else { seriesChanged("Serie guardada en Google Calendar.", place, split: scope == .following ? event : nil) }
                }
                let queued = scope == .this
                    ? try runtime.calendar.updateInBackground(event, to: changed, done: bgDone)
                    : try runtime.calendar.updateSeriesInBackground(event, to: changed, scope: scope, done: bgDone)
                ticket = runtime.calendar.undoTicket
                if queued {
                    retryMoves[event.eventID] = nil
                    blockWrites[event.eventID] = (token, .pending)
                    if scope == .this, let ticket, ticket.isUseful {
                        fillUndo(place, "Bloque cambiado.", telling: telling(ticket)) { [weak self] in try self?.undoCalendar(ticket); undone = true; replanned?(); self?.render() }
                    } else { blockSeries(place) }
                    replanned = replanSessions(from: event, to: changed)
                    try saveKind(draft, of: event)
                    saveBlockTasks(taskIDs, for: event.eventID)
                    closeEditor(); render(); return
                }
                try runtime.calendar.update(event, to: changed, scope: scope)
                retryMoves[event.eventID] = nil; blockWrites[event.eventID] = nil
                replanned = replanSessions(from: event, to: changed)
                try saveKind(draft, of: event)
                saveBlockTasks(taskIDs, for: event.eventID)
                closeEditor(); render()
                let done = runtime.calendar.undoTicket
                if scope == .this, done.isUseful { offerUndo("Guardado en Google Calendar.", place: place, telling: telling(done)) { [weak self] in try self?.undoCalendar(done); replanned?(); self?.render() } }
                else { seriesChanged("Serie guardada en Google Calendar.", place, split: scope == .following ? event : nil) }
            } catch { dropUndo(place); shell?.notify(error.localizedDescription) }
        }
    }

    /// Deep work ↔ normal, kept by Deep Work (never in Google) for the whole series. Refused while this block's own
    /// session runs, since its watch already started; another block's session does not block it.
    func kindChanges(_ draft: PlannerBlockDraft, of event: CalendarEvent) -> Bool {
        let kind = runtime.calendar.workKind(event)
        return ["deep", "shallow"].contains(kind) && (kind == "deep") != draft.deep
    }
    func kindChangeAllowed(_ draft: PlannerBlockDraft, of event: CalendarEvent) -> Bool {
        guard kindChanges(draft, of: event), openSession.map({ sessionBlock($0) == event.eventID }) == true else { return true }
        shell?.notify("Termina la sesión de este bloque para cambiar si es deep work."); return false
    }
    func saveKind(_ draft: PlannerBlockDraft, of event: CalendarEvent) throws {
        guard kindChanges(draft, of: event) else { return }
        try runtime.calendar.setKind(draft.deep ? "deep" : "shallow", event: event, otherSessionRuns: openSession != nil)
    }

    // MARK: BloqueGestos

    /// What to ask before `event` becomes `fields` (nil: it is deleted): a repeating one, «Solo este / Este y los siguientes /
    /// Todos»; one with guests, that Google writes to them. `run` gets the event to write over, as it is
    /// once he has answered, and its fields, with his yes; the rest goes straight. `clashed`: the same was changed elsewhere meanwhile; without it, his stays.
    /// `showing`: where the blocks go if he says yes; they are seen there while it asks.
    func withScope(_ event: CalendarEvent, verb: String, to fields: CalendarEvent?, showing: [PlannerRearrangement.Move] = [], clashed: ((CalendarEvent, [String]) -> Void)? = nil, cancelled: @escaping () -> Void = {},
                   _ run: @escaping (CalendarScope, CalendarEvent, CalendarEvent) -> Void) {
        func told(_ scope: CalendarScope) -> Int { fields?.guestsTold(over: event, scope: scope) ?? 0 }
        let asks = event.shared || fields?.shared == true, all = asks ? told(.this) : 0, split = asks && event.recurrent ? told(.following) : 0
        let listed = event.guestsListed || fields?.guestsListed == true
        let held = event.recurrent ? runtime.calendar.held(event, to: fields) : []
        let warning = fields == nil ? asks ? Self.untold(event.guestsTold(over: nil), listed) : nil : all > 0 ? Self.told(all, listed)
            : split > 0 && !held.contains(.following) ? "«Este y los siguientes» cambia el enlace de la reunión: se avisará a \(Self.guests(split, listed))." : nil
        // Before asking anything of its guests: what cannot be done yet is not offered.
        let note = held.isEmpty ? warning : [warning, "El cambio anterior de esta serie aún no ha llegado a Google. Cuando llegue, repite este para elegir lo que ahora sale apagado."].compactMap { $0 }.joined(separator: " ")
        func go(_ scope: CalendarScope, _ over: CalendarEvent, _ fields: CalendarEvent) { var agreed = fields; agreed.tellsGuests = told(scope) > 0; run(scope, over, agreed) }
        guard event.recurrent || note != nil else { go(.this, event, fields ?? event); return }
        screen.planner.closeScope(); proposed = showing
        screen.planner.askScope(verb: verb, title: event.title, repeats: event.recurrent, note: note, button: fields == nil ? verb : verb + " y avisar",
                                writes: all > 0 ? Set(PlannerScope.allCases) : split > 0 ? [.following] : [], held: Set(held.compactMap { PlannerScope(rawValue: $0.rawValue) })) { [weak self] answer in
            self?.proposed = []
            guard let scope = answer.map({ CalendarScope(rawValue: $0.rawValue) ?? .this }) else { cancelled(); return }
            guard let self, let fields, let now = known(event.eventID), now != event else { go(scope, event, fields ?? event); return }
            // It goes over the event as it is by now: somebody who came with the question on screen is asked about too.
            let (again, clash) = now.taking(fields, over: event)
            if !clash.isEmpty, let clashed { clashed(now, clash); return }
            if now.newcomers(since: event) { withScope(now, verb: verb, to: again, showing: showing, clashed: clashed, cancelled: cancelled, run); return }
            go(scope, now, again)
        }
    }
    /// «de 12:00 a 13:00», or «el 24, de 12:00 a 13:00», for a notice.
    static func hours(_ event: CalendarEvent, _ calendar: Calendar) -> String {
        let day = CalendarDates.parse(event.start).map { calendar.isDateInToday($0) ? "" : "el \(calendar.component(.day, from: $0)), " } ?? ""
        return day + (event.allDay ? "todo el día" : "de \(clock(event.start, calendar)) a \(clock(event.end, calendar))")
    }
    /// `listed`: how many they are is known.
    static func guests(_ count: Int, _ listed: Bool) -> String { listed ? count == 1 ? "1 invitado" : "\(count) invitados" : "sus invitados" }
    static func told(_ count: Int, _ listed: Bool) -> String { "Se avisará a \(guests(count, listed))." }
    /// Google sends nothing for a deletion made here.
    static func untold(_ count: Int, _ listed: Bool) -> String { !listed ? "Sus invitados no recibirán aviso." : count == 1 ? "Su invitado no recibirá aviso." : "Los \(count) invitados no recibirán aviso." }
    func createTitled(_ title: String, start: Date, end: Date) {
        let fields = CalendarEvent(calendarID: runtime.calendar.settings.destination, title: title, start: CalendarDates.text(start), end: CalendarDates.text(end))
        createNow(fields, kind: "deep", notice: "Bloque creado en Google Calendar.")
    }
    func saveBlockTasks(_ ids: [String], for blockID: String) {
        let existing = Dictionary((state.blockTasks[blockID] ?? []).map { ($0.taskID, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        let list = ids.filter { seen.insert($0).inserted }.map { existing[$0] ?? BlockTask(taskID: $0, minutes: 0) }
        state.blockTasks[blockID] = list.isEmpty ? nil : list
        if list.isEmpty { state.blockDays.removeValue(forKey: blockID) } else { noteBlockDay(blockID) }
        saveState()
    }
    /// Every new block: on screen at once with its «Deshacer» while Google is written in the background (a refusal takes
    /// it away and says why); a store that writes only synchronously waits as before. False: nothing was created.
    @discardableResult func createNow(_ fields: CalendarEvent, kind: String, notice: String, tasks: [String] = [], undone: (() -> Void)? = nil) -> Bool {
        do {
            let token = UUID()
            var shownID: String?, undoToken: UUID?, ticket: CalendarUndoTicket?
            let undo: () throws -> Void = { [weak self] in
                if let ticket { try self?.undoCalendar(ticket) }
                undone?()
                if let self, let shownID {
                    let id = runtime.calendar.currentID(shownID)
                    googleCache.removeAll { $0.eventID == id }; blockWrites.removeValue(forKey: id)
                    if state.blockTasks.removeValue(forKey: id) != nil || state.blockTasks.removeValue(forKey: shownID) != nil {
                        state.blockDays.removeValue(forKey: id); state.blockDays.removeValue(forKey: shownID); saveState()
                    }
                }
                self?.render()
            }
            let answered: (Error?) -> Void = { [weak self] error in
                guard let self else { return }
                if let shownID {
                    if error != nil {
                        blockWrites[shownID] = nil; googleCache.removeAll { $0.eventID == shownID }
                        discardUnstartedChecklist(shownID)
                    } else {
                        let realID = runtime.calendar.currentID(shownID)
                        if realID != shownID, let carried = state.blockTasks.removeValue(forKey: shownID) {
                            state.blockTasks[realID] = carried
                            state.blockDays.removeValue(forKey: shownID); noteBlockDay(realID); saveState()
                        }
                        settleWrite(shownID, token: token, error: nil)
                    }
                }
                if let error {
                    shell?.dropUndo(undoToken)
                    let kept = shownID.map(givenBack) == true; render()
                    if !kept { shell?.notify(error.localizedDescription) }
                    return
                }
                render()
                if let undoToken, let live = liveUndo, live.token == undoToken, now() < live.deadline {
                    shell?.offerUndo(notice, id: undoToken, action: live.action)
                } else { shell?.fillUndo(undoToken, notice) }
            }
            if let shown = try runtime.calendar.createInBackground(fields, kind: kind, done: answered) {
                shownID = shown.eventID; ticket = runtime.calendar.undoTicket; keepShown(shown)
                if !tasks.isEmpty { saveBlockTasks(tasks, for: shown.eventID) }
                blockWrites[shown.eventID] = (token, .pending)
                render()
                offerUndo(reading.stale ? "Guardado en local hasta reconectar Google." : "Guardando en Google Calendar…", action: undo)
                undoToken = liveUndo?.token
            } else {
                try coalescingRenders {
                    let created = try runtime.calendar.create(fields, kind: kind); ticket = runtime.calendar.undoTicket
                    shownID = created.eventID
                    if !tasks.isEmpty { saveBlockTasks(tasks, for: created.eventID) }
                    render()
                }
                offerUndo(notice, action: undo)
            }
            return true
        } catch { shell?.notify(error.localizedDescription); render(); return false }
    }
    /// A copy of `event` at new times, in its calendar, with its colour, notes and task; no guests, no Meet, no rule.
    func copy(_ event: CalendarEvent, start: Date, end: Date, notice: String) {
        var fields = event
        fields.eventID = ""; fields.externalID = ""; fields.seriesID = ""; fields.originalStart = ""; fields.recurrent = false; fields.recurrence = []
        fields.attendees = []; fields.hasOtherAttendees = false; fields.hasRoom = false; fields.meetURL = ""; fields.addMeet = false; fields.isOwn = true; fields.editable = true
        fields.start = CalendarDates.text(start); fields.end = CalendarDates.text(end)
        if let taskID = OrganizerPlan.taskID(url: event.url) { fields.url = OrganizerPlan.blockURL(taskID: taskID) }
        let kind = runtime.calendar.workKind(event)
        createNow(fields, kind: ["deep", "shallow", "personal"].contains(kind) ? kind : "deep", notice: notice, tasks: checklist(event))
    }
    /// ⌘D: right after the original.
    func duplicateBlock(_ id: String) {
        guard let event = event(id), let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return }
        copy(event, start: end, end: end.addingTimeInterval(end.timeIntervalSince(start)), notice: "Bloque duplicado.")
    }
    /// ⌘V: the copied block at the slot under the pointer, with its length.
    func pasteBlock(at time: Date) {
        guard let event = blockClipboard, let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return }
        copy(event, start: time, end: time.addingTimeInterval(end.timeIntervalSince(start)), notice: "Bloque pegado.")
    }
    func recolorBlock(_ id: String, _ colorID: String) {
        guard !refusesWorked(id), let event = event(id), event.colorID != colorID else { return }
        if runningBlock?.eventID == id { stillHere() }
        var fields = event; fields.colorID = colorID
        withScope(event, verb: "Guardar", to: fields) { [weak self] scope, event, fields in
            guard let self else { return }
            let place = shell?.holdUndo()
            do {
                let answered: (Error?) -> Void = { [weak self] error in
                    if let error { self?.shell?.dropUndo(place); self?.shell?.notify(error.localizedDescription) }
                    self?.render()
                }
                let queued = scope == .this
                    ? try runtime.calendar.updateInBackground(event, to: fields, done: answered)
                    : try runtime.calendar.updateSeriesInBackground(event, to: fields, scope: scope, done: answered)
                if !queued { try runtime.calendar.update(event, to: fields, scope: scope) }
                let ticket = runtime.calendar.undoTicket
                render()
                guard scope == .this, ticket.isUseful else { seriesChanged("Color cambiado en la serie.", place, split: scope == .following ? event : nil); return }
                offerUndo("Color cambiado.", place: place) { [weak self] in try self?.undoCalendar(ticket); self?.render() }
            } catch { shell?.dropUndo(place); shell?.notify(error.localizedDescription) }
        }
    }
    /// ⌫ or the trash: no question unless it repeats or has guests, «Deshacer» for 8 s and ⌘Z after. The linked task is kept (it goes back to «sin hora»)
    /// and the block's tasks go back to the bandeja at once; «Deshacer», or Google refusing the delete, puts them in it
    /// again. A session open on the block ends with it (its time is kept); «Deshacer» brings the block back, not the timer.
    func deleteBlock(_ id: String, transfer: (notice: String, leave: () -> Void, undo: () -> Void)? = nil) {
        // Google holds what was worked in it: it goes with its session, in History.
        guard !refusesWorked(id), let event = event(id) else { return }
        withScope(event, verb: "Eliminar", to: nil) { [weak self] scope, _, _ in
            guard let self else { return }
            do {
                let running = openSession.map { self.sessionBlock($0) == id } == true
                // Its tasks leave with it (they are back in the bandeja); kept to come back with the block.
                hold(id, id, after: nil)
                let released = (tasks: state.blockTasks.removeValue(forKey: id), day: state.blockDays.removeValue(forKey: id))
                saveState()
                // Back on the block's id, or on the copy «Deshacer» recreates (a delete is undone by creating it again).
                let restore: (String) -> Void = { [weak self] target in
                    guard let self, released.tasks != nil else { return }
                    state.blockTasks[target] = released.tasks; state.blockDays[target] = released.day; saveState()
                }
                // One occurrence or block leaves at once; Google's refusal puts it back and says why: nothing to undo.
                var offered: UUID?
                let answered: (Error?) -> Void = { [weak self] error in
                    guard let self, let error else { return }
                    // Brought back meanwhile, its tasks are already in it (`keep`).
                    dropUndo(offered); if state.held[id]?.refused != true { restore(id) }; transfer?.leave(); render(); shell?.notify(error.localizedDescription)
                }
                // Refused at once (validation, no access): the tasks never leave the block.
                do {
                    let quick = scope == .this
                        ? try runtime.calendar.removeInBackground(event, done: answered)
                        : try runtime.calendar.removeSeriesInBackground(event, scope: scope, done: answered)
                    if !quick { try runtime.calendar.remove(event, scope: scope) }
                } catch { restore(id); transfer?.leave(); render(); throw error }
                if running { do { try runtime.commands.finish() } catch { shell?.notify(error.localizedDescription) } }
                let ticket = runtime.calendar.undoTicket
                screen.planner.select(nil); render()
                let title = event.title.isEmpty ? "Bloque" : "«\(event.title)»", ended = running ? " · sesión terminada" : ""
                guard scope == .this else { shell?.notify("\(title) eliminado en Google Calendar.\(ended)"); offered = blockSeries(nil); return }
                offered = offerUndo(transfer?.notice ?? "\(title) eliminado\(ended)", telling: telling(ticket)) { [weak self] in
                    guard let self else { return }
                    defer { render() }
                    try undoCalendar(ticket)
                    restore(runtime.calendar.restoredEventID ?? id)
                    transfer?.leave(); transfer?.undo()
                    // Google frees the room with the event: the one made again has none.
                    if event.hasRoom { shell?.notify("\(title) ha vuelto sin su sala: resérvala otra vez en Google Calendar." + (event.meetURL.isEmpty ? "" : " El enlace del Meet puede ser nuevo.")) }
                }
            } catch { shell?.notify(error.localizedDescription) }
        }
    }
}

extension String {
    var capitalizedFirstLetter: String { prefix(1).uppercased() + dropFirst() }
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

@MainActor extension CalendarEvent {
    /// This event with what `mine` changed of `seen`, and nothing else; `clash`: what of it had been changed here too, to something else, in words.
    func taking(_ mine: CalendarEvent, over seen: CalendarEvent) -> (event: CalendarEvent, clash: [String]) {
        var result = self, clash: [String] = []
        func take<T: Equatable>(_ path: WritableKeyPath<CalendarEvent, T>, _ name: String) {
            guard mine[keyPath: path] != seen[keyPath: path] else { return }
            if self[keyPath: path] != seen[keyPath: path], self[keyPath: path] != mine[keyPath: path], !clash.contains(name) { clash.append(name) }
            result[keyPath: path] = mine[keyPath: path]
        }
        // Its hours are one thing, however each is written.
        func same(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool { a.allDay == b.allDay && DesktopOrganizer.same(a.start, b.start) && DesktopOrganizer.same(a.end, b.end) }
        if !same(mine, seen) {
            if !same(self, seen), !same(self, mine) { clash.append("la hora (\(DesktopOrganizer.hours(self, .current)))") }
            result.start = mine.start; result.end = mine.end; result.allDay = mine.allDay
        }
        take(\.title, "el título"); take(\.notes, "las notas"); take(\.recurrence, "la repetición"); take(\.calendarID, "el calendario"); take(\.url, "la tarea")
        take(\.reminderMinutes, "el aviso"); take(\.colorID, "el color")
        // Its video call is one thing, asked for or with its link by now: he takes it away or he wants one, and the one that is there does.
        func has(_ event: CalendarEvent) -> Bool { event.addMeet || !event.meetURL.isEmpty }
        if has(mine) != has(seen) || mine.meetURL != seen.meetURL {
            if !has(mine) {
                if !seen.meetURL.isEmpty, !meetURL.isEmpty, meetURL != seen.meetURL { clash.append("la videollamada") }
                result.meetURL = ""; result.addMeet = false
            } else if !has(self) { result.meetURL = mine.meetURL; result.addMeet = mine.addMeet }
        }
        return (result, clash)
    }
}

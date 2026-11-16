import AppKit
import CalendarDomain
import TasksDomain
import ActivityDomain
import PlannerUI
import RoutinesDomain
import AssistantDomain
import AssistantUI

/// One step «Deshacer» reverts after a saved proposal, newest first.
enum OrganizerUndoStep {
    case created(CalendarEvent)
    case edited(saved: CalendarEvent, before: CalendarEvent)
    /// A block's description written (what was done in it); undone by writing the old description back.
    case noted(saved: CalendarEvent, before: CalendarEvent)
    case deleted(CalendarEvent, kind: String)
    case unit(String)
    case dayChange(String)
}

/// The AI panel of the organizer: gathers each flow's context from the same data the planner draws, streams the
/// local AI's reply and applies the ticked proposals through the task engine and the calendar runtime. The AI only
/// proposes: it never deletes or archives tasks, and blocks are removed only when Deep Work created them.
extension DesktopOrganizer {
    static let blockColor = OrganizerStyle.rgb(0x6F86E3)

    func connectAssistant() {
        composer.onChooseFlow = { [weak self] flow in flow == .closeDay ? self?.openCloseDay() : self?.openFlow(flow) }
        composer.onSend = { [weak self] flow, context, messages in self?.sendToAssistant(flow, context, messages) }
        composer.onCancel = { [weak self] in self?.cancelAssistant() }
        composer.onHide = { [weak self] in self?.setAIOpen(false) }
        composer.onAsk = { [weak self] question in self?.openFlow(.chat, ask: question) }
        composer.onNewConversation = { [weak self] in self?.openFlow(.chat) }
        composer.onReopen = { [weak self] conversation in self?.openFlow(conversation.flow, resume: conversation) }
        composer.proposals.onSave = { [weak self] items in self?.saveProposal(items) }
        composer.proposals.onMoveToTomorrow = { [weak self] ids in self?.moveToTomorrow(ids) }
        composer.proposals.onUndo = { [weak self] in self?.undoProposal() }
        composer.proposals.onDiscard = { [weak self] in
            guard let self, let context = aiContext ?? composer.context, let places = aiPlaces else { return }
            gestorDiscarded()
            composer.proposals.show(nil, context: context, places: places); closeDayAnswered()
            if composer.flow == .replan { answerDrift(saved: false) }
            render()
        }
        screen.aiPanel.addSubview(composer)
        // The bar's Claude button and ⌘J open and close the panel.
        screen.onClaude = { [weak self] in self?.toggleClaude() }
        screen.planner.onReplan = { [weak self] in self?.openFlow(.replan) }
        screen.planner.onAskHistory = { [weak self] text in self?.openFlow(.question, ask: text) }
    }

    func toggleClaude() { setAIOpen(!screen.aiOpen) }

    /// Opening the panel with nothing under way starts a free conversation (ClaudeVacio).
    func setAIOpen(_ open: Bool) {
        if open, composer.flow == nil { openFlow(.chat); return }
        if !open { flowOpening += 1 } // a flow still reading when the panel closes never lands
        screen.aiOpen = open
        focusPlanner(on: open ? composer.flow : nil)
        if open {
            let check = services.assistant.unavailable
            Task { [weak self] in
                let reason = await Task.detached { check() }.value
                guard let self else { return }
                if case .unavailable = composer.phase, reason == nil { composer.setUnavailable(nil) }
                else if let reason { composer.setUnavailable(reason) }
            }
        }
        render()
    }

    /// A flow about one day shows that day in the planner (tomorrow when organizing it, today otherwise) and the
    /// column the matching tab; the free chat keeps the range on screen. Hiding the panel gives back the range that
    /// was on screen before a flow changed it.
    func focusPlanner(on flow: AssistantFlow?) {
        composer.layoutStyle = .aside
        composer.stamp = screen.aiOpen ? conversationStamp(flow) : nil
        composer.suggestions = flow == .closeDay ? historySuggestions() : []
        guard screen.aiOpen else {
            if let (mode, anchor) = rangeBeforeAI { self.mode = mode; self.anchor = anchor; rangeBeforeAI = nil }
            return
        }
        guard let flow, flow != .chat, flow != .question else { return }
        if rangeBeforeAI == nil { rangeBeforeAI = (mode, anchor) }
        let today = calendar.startOfDay(for: now())
        mode = .day
        anchor = flow == .organizeTomorrow ? calendar.date(byAdding: .day, value: 1, to: today)! : today
        switch flow {
        case .organizeTomorrow: screen.column.select(.later)
        case .inbox: screen.column.select(.inbox)
        case .replan, .closeDay: screen.column.select(.now)
        default: break
        }
    }

    /// The muted line on top of the conversation (ClaudeConversacion): «Hoy, 12:38».
    func conversationStamp(_ flow: AssistantFlow?) -> String {
        let format = DateFormatter(); format.locale = Locale(identifier: "es_ES"); format.calendar = calendar
        format.timeZone = calendar.timeZone; format.dateFormat = "H:mm"
        return "Hoy, " + format.string(from: now())
    }

    /// The empty panel's chips (ClaudeVacio): the older flows, then questions; «Cerrar el día» has its dot while the
    /// close is offered.
    func claudeStarters() -> [AssistantStarter] {
        let inbox = screen.column.openCount(.inbox)
        return [
            AssistantStarter("Planificar mi día", action: .flow(.replan)),
            AssistantStarter("¿Qué hago ahora?", action: .ask("¿Qué hago ahora?")),
            AssistantStarter("Cerrar el día", dot: state.closeDay.open, action: .flow(.closeDay)),
            AssistantStarter("Organizar mañana", action: .flow(.organizeTomorrow)),
            AssistantStarter(inbox > 0 ? "Ordenar bandeja · \(inbox)" : "Ordenar bandeja", action: .flow(.inbox)),
            AssistantStarter("¿Cuánto profundo llevo esta semana?", action: .ask("¿Cuánto profundo llevo esta semana?")),
        ]
    }

    /// Questions the Cierre offers about the history: the week's distractions, this month's main project and the
    /// same weekday a week ago.
    func historySuggestions() -> [String] {
        let now = now(), today = calendar.startOfDay(for: now)
        let month = calendar.dateInterval(of: .month, for: today) ?? DateInterval(start: today, duration: 86_400)
        let figures = OrganizerPlan.figures(read(month), range: month, now: now, completed: 0)
        var questions = ["¿Qué me distrajo esta semana?"]
        if let project = figures.projects.max(by: { $0.minutes < $1.minutes }) { questions.append("¿Cuánto llevo en \(project.name) este mes?") }
        let format = DateFormatter(); format.locale = Locale(identifier: "es_ES"); format.calendar = calendar; format.dateFormat = "EEEE"
        questions.append("Compara con el \(format.string(from: today)) pasado")
        return questions
    }

    // MARK: Context

    /// Opens a flow: reads usage and the AI's availability off the main thread, then hands the composer the flow's
    /// context. A history question is sent as typed.
    func openFlow(_ flow: AssistantFlow, ask question: String? = nil, resume conversation: AIConversation? = nil) {
        screen.aiOpen = true
        focusPlanner(on: flow)
        render()
        let span = assistantSpan(), mac = services.macUsage, phone = services.iPhoneUsage, check = services.assistant.unavailable
        let reference = services.reference, now = now()
        flowOpening += 1
        let opening = flowOpening
        Task { [weak self] in
            async let notes = flow == .chat || flow == .closeDay ? reference(now) : AssistantReference()
            let (reason, usage) = await Task.detached { () -> (AssistantUnavailable?, [UsageInterval]) in
                var all = mac(span.start, span.end)
                if case let .success(values) = phone(span.start) { all += values.filter { $0.end > span.start && $0.start < span.end } }
                return (check(), all)
            }.value
            let read = await notes
            // A flow opened after this one, or a closed panel, wins over this slower read.
            guard let self, opening == flowOpening else { return }
            composer.setUnavailable(reason)
            aiSources = (usage, read.notes + (read.missing.isEmpty ? [] : [AssistantNote(scope: "Sin leer", text: read.missing.joined(separator: "\n"))]),
                         read.meetings, flow == .question ? span : nil, read.threads)
            let (context, places) = freshContext(flow)
            aiPlaces = places; aiContext = context; proposalOrigins = [:]
            composer.begin(flow: flow, context: context, places: places)
            if let conversation {
                composer.resume(conversation)
                // A conversation that already went to Claude no longer offers the chips (they would go to Claude too).
                if DayPlan.adjustments(conversation.messages) == nil { composer.suggestions = [] }
            }
            if let question { composer.send(question) }
            render()
        }
    }

    /// The flow's context as of now: the calendar and tasks as they are, plus what the flow read when it opened.
    func freshContext(_ flow: AssistantFlow) -> (AssistantContext, ProposalPlaces) {
        let sources = aiSources ?? ([], [], [], nil, [])
        var input = assistantInput(usage: sources.usage)
        input.notes = sources.notes; input.meetings = sources.meetings; input.threads = sources.threads
        return (AssistantContext(flow: flow, input: input, period: sources.period), proposalPlaces(input))
    }

    /// What the AI may see: four weeks back (history, hours of deep work) to a week ahead (free slots).
    func assistantSpan() -> DateInterval {
        let today = calendar.startOfDay(for: now())
        let week = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        return DateInterval(start: calendar.date(byAdding: .day, value: -28, to: week)!, end: calendar.date(byAdding: .day, value: 8, to: today)!)
    }

    func assistantInput(usage: [UsageInterval]) -> AssistantInput {
        let now = now(), span = assistantSpan()
        var reading = read(span)
        reading.usage = usage
        proposalVersions = Dictionary(reading.events.map { ($0.eventID, $0.fingerprint) }, uniquingKeysWith: { a, _ in a })
        let items = OrganizerPlan.items(reading, now: now)
        var input = AssistantInput(now: now, timeZone: calendar.timeZone)
        input.tasks = assistantTasks()
        let notes = Dictionary(reading.events.map { ($0.eventID, $0.notes) }, uniquingKeysWith: { a, _ in a })
        input.blocks = items.filter { $0.kind == .block }.map {
            let written = notes[$0.id] ?? ""
            return AssistantBlock(id: $0.id, taskID: $0.taskID, title: $0.title, start: $0.start, end: $0.end, deep: $0.depth == .deep,
                own: $0.editable, realMinutes: $0.realMinutes, iphoneMinutes: $0.iPhoneMinutes,
                doneTaskIDs: Self.doneTasks(written).map(\.id), work: Self.work(written), session: $0.session)
        }
        input.events = items.filter { $0.kind == .event }.map { AssistantSlot(id: $0.id, title: $0.title, start: $0.start, end: $0.end) }
        input.routines = items.filter { $0.kind == .routine }.map { AssistantSlot(id: $0.id, title: $0.title, start: $0.start, end: $0.end) }
        let iphone = usage.filter { $0.device == .iphone }.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) }
        let deep = Self.deepByHour(OrganizerPlan.sessions(reading, now: now, blockIDs: [:]), iphone: iphone, since: calendar.date(byAdding: .day, value: -28, to: calendar.startOfDay(for: now))!, calendar: calendar)
        input.deepRealByHour = deep.byHour; input.deepSessions = deep.sessions; input.deepDays = deep.days
        input.taskWork = Self.taskWork(items, now: now)
        input.appIntervals = usage.map {
            AssistantAppInterval(device: $0.device == .iphone ? .iphone : .mac, app: $0.appName ?? $0.bundleID, start: $0.start, end: $0.end)
        }
        let today = calendar.startOfDay(for: now)
        input.freeSlots = (0..<7).flatMap { offset -> [DateInterval] in
            let day = calendar.date(byAdding: .day, value: offset, to: today)!
            let dayItems = items.filter { $0.end > day && $0.start < calendar.date(byAdding: .day, value: 1, to: day)! }
            return OrganizerCapacity.gaps(items: dayItems, day: day, now: now, calendar: calendar)
        }
        input.periods = (0..<5).compactMap { back -> AssistantPeriod? in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -back, to: calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today),
                  let end = calendar.date(byAdding: .day, value: 7, to: start) else { return nil }
            return period(items, reading: reading, range: DateInterval(start: start, end: end), now: now)
        }
        return input
    }

    func assistantTasks() -> [AssistantTask] {
        tasks.items.map { item in
            AssistantTask(id: item.id, title: item.title, project: item.project, source: OrganizerText.source(item),
                day: item.due?.date, estimateMinutes: item.estimateMinutes, time: item.due?.time, done: item.completed, postponedCount: item.postponedCount,
                completedAt: item.completedAt.flatMap(OriginTime.instant))
        }
    }

    /// Real deep minutes by hour of day over the recent sessions (where Ángel works best): only their worked segments,
    /// iPhone time taken out, with how many sessions and days they come from.
    static func deepByHour(_ sessions: [OrganizerPlan.Session], iphone: [DateInterval], since: Date, calendar: Calendar)
        -> (byHour: [AssistantHourMinutes], sessions: Int, days: Int) {
        var minutes: [Int: Double] = [:], count = 0, days: Set<Date> = []
        for session in sessions where session.kind == "deep" && session.start >= since && !session.worked.isEmpty {
            count += 1; days.insert(calendar.startOfDay(for: session.start))
            for segment in session.worked {
                var cursor = segment.start
                while cursor < segment.end {
                    let hourEnd = calendar.dateInterval(of: .hour, for: cursor)?.end ?? segment.end
                    let slice = DateInterval(start: cursor, end: min(hourEnd, segment.end))
                    let phone = iphone.compactMap { $0.intersection(with: slice)?.duration }.reduce(0, +)
                    minutes[calendar.component(.hour, from: cursor), default: 0] += max(0, slice.duration - phone) / 60
                    cursor = slice.end
                }
            }
        }
        let byHour = minutes.keys.sorted().map { AssistantHourMinutes(hour: $0, minutes: Int(minutes[$0]!)) }.filter { $0.minutes > 0 }
        return (byHour, count, days.count)
    }

    /// Per task, the minutes planned in the blocks it was worked in and the minutes really worked (blocks and loose
    /// sessions): how far plans run over. Blocks never started say nothing about it.
    static func taskWork(_ items: [PlannerItem], now: Date) -> [AssistantTaskWork] {
        var work: [String: (planned: Int, real: Int)] = [:]
        for item in items where item.session != nil && item.start < now {
            guard let taskID = item.taskID else { continue }
            if item.kind == .block { work[taskID, default: (0, 0)].planned += Int(item.end.timeIntervalSince(item.start) / 60) }
            if item.kind == .block || item.kind == .session { work[taskID, default: (0, 0)].real += item.realMinutes }
        }
        return work.map { AssistantTaskWork(taskID: $0.key, plannedMinutes: $0.value.planned, realMinutes: $0.value.real) }
    }

    func period(_ items: [PlannerItem], reading: OrganizerReading, range: DateInterval, now: Date) -> AssistantPeriod {
        let figures = OrganizerPlan.figures(reading, range: range, now: now, completed: completed(in: range))
        let shallow = items.filter { ($0.kind == .block || $0.kind == .session) && $0.depth == .shallow && $0.start >= range.start && $0.start < range.end }
        var byHour: [Int: Double] = [:]
        for use in reading.usage where use.device == .iphone {
            guard let part = DateInterval(start: use.start, end: max(use.start, use.end)).intersection(with: range) else { continue }
            byHour[calendar.component(.hour, from: part.start), default: 0] += part.duration / 60
        }
        let format = DateFormatter(); format.locale = Locale(identifier: "es_ES"); format.timeZone = calendar.timeZone; format.dateFormat = "d MMM"
        return AssistantPeriod(label: "Semana del " + format.string(from: range.start).replacingOccurrences(of: ".", with: ""),
            start: range.start, end: range.end, deepPlannedMinutes: figures.deepPlanned, deepRealMinutes: figures.deepReal,
            shallowRealMinutes: shallow.reduce(0) { $0 + $1.realMinutes }, tasksDone: figures.tasksDone, iphoneMinutes: figures.iPhone,
            projectMinutes: Dictionary(figures.projects.map { ($0.name, $0.minutes) }, uniquingKeysWith: +),
            iphoneByHour: byHour.keys.sorted().map { AssistantHourMinutes(hour: $0, minutes: Int(byHour[$0]!)) })
    }

    func proposalPlaces(_ input: AssistantInput) -> ProposalPlaces {
        let titles = Dictionary(reading.events.map { ($0.eventID, $0.calendarTitle) }, uniquingKeysWith: { a, _ in a })
        var calendars: [String: ProposalCalendar] = [:]
        for block in input.blocks { calendars[block.id] = ProposalCalendar(name: titles[block.id].flatMap { $0.isEmpty ? nil : $0 } ?? "Bloques", color: Self.blockColor) }
        let destination = runtime.calendar.settings.destination
        let name = reading.events.first { $0.calendarID == destination && !$0.calendarTitle.isEmpty }?.calendarTitle ?? "Bloques"
        let today = calendar.startOfDay(for: now())
        return ProposalPlaces(blockCalendars: calendars, newBlocks: ProposalCalendar(name: name, color: Self.blockColor), now: now(),
            timeZone: calendar.timeZone, blocks: input.blocks.filter { $0.taskID != nil && $0.end > today })
    }

    // MARK: Conversation

    /// One turn: tokens reach the composer in order on the main queue; the reply is parsed by `ProposalParser`.
    func sendToAssistant(_ flow: AssistantFlow, _ opened: AssistantContext, _ messages: [AssistantMessage]) {
        aiTurn?.cancel()
        // A conversation left open for hours must not plan from the hour it opened: «ahora», free slots and blocks are
        // read again, and the reply is checked against this same context.
        // The list on screen keeps the context, calendars and Google versions it was proposed with until a reply brings
        // a new list: saving it after this send must still refuse a block changed in Google since that proposal.
        let shownVersions = proposalVersions
        let (context, places) = aiSources == nil ? (opened, aiPlaces) : { let fresh = freshContext(flow); return (fresh.0, Optional(fresh.1)) }()
        let sentVersions = proposalVersions
        proposalVersions = shownVersions
        if let places, aiSources != nil { composer.refresh(context: context, places: places) }
        // «Planificar mi día» opens with a plan computed here, at once, and so do its adjustment chips; Claude answers
        // whatever else Ángel asks for, and from then on the chips are gone.
        if let asked = DayPlan.adjustments(messages), let plan = DayPlan.reply(context, adjustments: asked) {
            aiTurn = nil; aiTurnID = nil
            if plan.proposal != nil { aiContext = context; proposalVersions = sentVersions; if let places { aiPlaces = places } }
            composer.finish(plan)
            composer.suggestions = plan.proposal == nil && asked.isEmpty ? [] : DayPlan.Adjustment.allCases.map(\.rawValue)
            render()
            return
        }
        if flow == .replan { composer.suggestions = [] }
        let send = services.assistant.send, composer = composer
        let turn = UUID()
        aiTurnID = turn
        // Cleared before the composer hears the end: `finish` may send a queued message, which starts the next turn.
        let end = { [weak self] in if self?.aiTurnID == turn { self?.aiTurn = nil; self?.aiTurnID = nil } }
        aiTurn = Task { [weak self] in
            do {
                let reply = try await send(flow, context, messages, { token in
                    DispatchQueue.main.async { if !Task.isCancelled { MainActor.assumeIsolated { composer.receive(token: token) } } }
                }, {
                    DispatchQueue.main.async { if !Task.isCancelled { MainActor.assumeIsolated { composer.reasoning() } } }
                })
                // Tokens queued before the reply land first.
                await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
                guard !Task.isCancelled else { return }
                end()
                if reply.proposal != nil, let self {
                    self.aiContext = context; self.proposalVersions = sentVersions
                    if let places { self.aiPlaces = places }
                }
                composer.finish(reply)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                end()
                composer.fail(error as? AssistantUnavailable ?? .failed(error.localizedDescription))
            }
            self?.render()
        }
    }

    func cancelAssistant() { aiTurn?.cancel(); aiTurn = nil; aiTurnID = nil }

    // MARK: Saving

    /// «Guardar»: applies the ticked items in dependency order. An item whose requirement did not apply is not sent.
    /// Gestor's plan reads its origins again first, and a block whose hour has passed meanwhile is not created.
    func saveProposal(_ items: [ProposalItem]) {
        let gestor = gestorSaving(items)
        gestorUndoable = nil
        composer.proposals.saving = .saving
        Task {
            if gestor != nil { await tasks.refresh(now: now()) }
            var results: [String: ProposalItemResult] = [:], steps: [OrganizerUndoStep] = []
            for item in Self.ordered(items) {
                if let missing = item.dependsOn.first(where: { results[$0] != .applied }) { results[item.id] = .waiting(on: missing); continue }
                if gestor != nil, item.kind == .createBlock, let start = item.start, start < now().addingTimeInterval(-60) {
                    results[item.id] = .failed("Su hora ya pasó; no se creó."); continue
                }
                let (result, done) = await apply(item)
                results[item.id] = result; steps += done
            }
            finishSaving(results, steps: steps)
            if let gestor { gestorSaved(gestor, results) }
        }
    }

    /// «Pasar a mañana» in the Cierre: the ticked tasks' day becomes tomorrow; results by task id.
    func moveToTomorrow(_ taskIDs: [String]) {
        composer.proposals.saving = .saving
        let tomorrow = RoutineDays.key(calendar.date(byAdding: .day, value: 1, to: now())!, calendar)
        Task {
            var results: [String: ProposalItemResult] = [:], steps: [OrganizerUndoStep] = []
            for id in taskIDs {
                let (result, done) = await setDue(id, day: tomorrow)
                results[id] = result; steps += done
            }
            finishSaving(results, steps: steps)
        }
    }

    func finishSaving(_ results: [String: ProposalItemResult], steps: [OrganizerUndoStep]) {
        proposalUndo = steps
        composer.proposals.saving = .saved(results)
        closeDayAnswered()
        if composer.flow == .replan { answerDrift(saved: !steps.isEmpty) }
        render()
    }

    /// «Deshacer»: reverts what the last save applied, newest first (calendar writes and engine units).
    func undoProposal() {
        let steps = proposalUndo; proposalUndo = []
        gestorUndone()
        Task {
            var failed = false
            for step in steps.reversed() {
                do {
                    switch step {
                    case let .created(event): try runtime.calendar.delete(event)
                    case let .edited(saved, before): try runtime.calendar.edit(saved, title: before.title, start: before.start, end: before.end)
                    case let .noted(saved, before): try unnote(saved, before)
                    case let .deleted(event, kind): try runtime.calendar.create(title: event.title, start: event.start, end: event.end, kind: kind, url: event.url)
                    case let .dayChange(id):
                        let remaining = revert(dayChangeSteps[id] ?? [])
                        dayChangeSteps[id] = remaining
                        if !remaining.isEmpty { failed = true }
                    case let .unit(id):
                        let unit = await tasks.undo(unitID: id)
                        if let status = unit?.status, status != .undone, status != .undoing { failed = true }
                    }
                } catch { failed = true }
            }
            composer.proposals.saving = .editing
            render()
            shell?.notify(failed ? "Algunos cambios no se pudieron deshacer; revisa Estados." : "Cambios de la IA deshechos.")
        }
    }

    static func ordered(_ items: [ProposalItem]) -> [ProposalItem] {
        var done: Set<String> = [], result: [ProposalItem] = []
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func visit(_ item: ProposalItem, _ path: Set<String>) {
            guard !done.contains(item.id), !path.contains(item.id) else { return }
            for id in item.dependsOn { if let dependency = byID[id] { visit(dependency, path.union([item.id])) } }
            done.insert(item.id); result.append(item)
        }
        items.forEach { visit($0, []) }
        return result
    }

    /// Fresh calendar events around the proposal (writes must use the current etag).
    func freshEvents() -> [CalendarEvent] {
        let today = calendar.startOfDay(for: now())
        return runtime.calendar.events(in: CalendarRange(start: calendar.date(byAdding: .day, value: -1, to: today)!,
            end: calendar.date(byAdding: .day, value: 15, to: today)!)).events
    }

    func ownBlock(_ id: String?, in events: [CalendarEvent]) -> CalendarEvent? {
        guard let id, let event = events.first(where: { $0.eventID == id }), event.ownedWithoutGuests,
              OrganizerPlan.isBlock(event, kind: runtime.calendar.workKind(event)) else { return nil }
        return event
    }

    func apply(_ item: ProposalItem) async -> (ProposalItemResult, [OrganizerUndoStep]) {
        let gone = ProposalItemResult.failed("El bloque ya no está o no lo creó Deep Work.")
        let changed = ProposalItemResult.failed("El bloque cambió en Google desde la propuesta; no se tocó.")
        do {
            switch item.kind {
            case .moveBlock:
                // Google first (it frees or takes the slot), then the origin; a definite origin failure reverts Google.
                guard let event = ownBlock(item.blockID, in: freshEvents()), let start = item.start, let end = item.end else { return (gone, []) }
                guard unchanged(event) else { return (changed, []) }
                let saved = try runtime.calendar.edit(event, title: event.title, start: CalendarDates.text(start), end: CalendarDates.text(end))
                let edit = OrganizerUndoStep.edited(saved: saved, before: event)
                // A task's block moved to another day carries the task's day in its origin.
                guard let taskID = OrganizerPlan.taskID(url: event.url), let task = tasks.item(id: taskID),
                      let old = CalendarDates.parse(event.start), !calendar.isDate(old, inSameDayAs: start), task.due?.date == RoutineDays.key(old, calendar)
                else { return (.applied, [edit]) }
                let (result, unit) = await confirm(TaskWriteUnit(title: task.title, writes: [TaskWrite(.setDue(TaskDue(date: RoutineDays.key(start, calendar), time: task.due?.time)), taskID: taskID)]), task)
                return finishDayChange(result, blocks: [edit], unit: unit)
            case .createBlock:
                guard let start = item.start, let end = item.end else { return (.failed("Falta la hora."), []) }
                if item.taskID == nil, let title = item.title {
                    let saved = try runtime.calendar.create(title: title, start: CalendarDates.text(start), end: CalendarDates.text(end), kind: "deep", url: "")
                    return (.applied, [.created(saved)])
                }
                guard let taskID = item.taskID, let task = tasks.item(id: taskID) else { return (.failed("La tarea ya no está."), []) }
                let saved = try runtime.calendar.create(title: task.title, start: CalendarDates.text(start), end: CalendarDates.text(end), kind: "deep", url: OrganizerPlan.blockURL(taskID: taskID))
                return (.applied, [.created(saved)])
            case .createEvent:
                guard let title = item.title, let start = item.start, let end = item.end else { return (.failed("Falta la hora."), []) }
                // «personal»: an event, not a work block the organizer may move.
                let saved = try runtime.calendar.create(title: title, start: CalendarDates.text(start), end: CalendarDates.text(end), kind: "personal", url: "")
                return (.applied, [.created(saved)])
            case .createTask:
                guard let title = item.title, let origin = proposalOrigins[item.id] ?? services.createIn?.origin else {
                    return (.failed("Conecta Todoist o Notion en Ajustes para crear tareas."), [])
                }
                return await createTask(title: title, due: item.due.map { TaskDue(date: $0) }, origin: origin, minutes: item.minutes)
            case .deleteOwnBlock:
                guard let event = ownBlock(item.blockID, in: freshEvents()) else { return (gone, []) }
                guard unchanged(event) else { return (changed, []) }
                let kind = runtime.calendar.workKind(event)
                try runtime.calendar.delete(event)
                return (.applied, [.deleted(event, kind: kind)])
            case .setDue:
                guard let taskID = item.taskID, let due = item.due else { return (.failed("Falta la fecha."), []) }
                return await setDue(taskID, day: due)
            case .setLabel:
                guard let taskID = item.taskID, let task = tasks.item(id: taskID), let label = item.label else { return (.failed("La tarea ya no está."), []) }
                return await confirm(TaskWriteUnit(title: task.title, writes: [TaskWrite(.setLabel(label.rawValue, add: true), taskID: taskID)]), task)
            case .complete:
                guard let taskID = item.taskID, let task = tasks.item(id: taskID) else { return (.failed("La tarea ya no está."), []) }
                return await confirm(TaskWriteUnit(title: task.title, writes: [TaskWrite(.complete, taskID: taskID)]), task)
            case .split:
                return await split(item)
            case .rename, .setEstimate, .reopen:
                guard let taskID = item.taskID, let task = tasks.item(id: taskID) else { return (.failed("La tarea ya no está."), []) }
                let change: TaskChange
                switch item.kind {
                case .rename:
                    guard let title = item.title else { return (.failed("Falta el título."), []) }
                    change = .setTitle(title)
                case .setEstimate: change = .setEstimate(item.minutes)
                default: change = .uncomplete
                }
                return await confirm(TaskWriteUnit(title: task.title, writes: [TaskWrite(change, taskID: taskID)]), task)
            case .noteDone, .noteWork:
                return try note(item)
            case .deleteTask:
                guard let taskID = item.taskID, let task = tasks.item(id: taskID) else { return (.failed("La tarea ya no está."), []) }
                // Todoist deletes the subtasks too and «Deshacer» only brings the task back.
                if task.origin == .todoist, tasks.items.contains(where: { $0.parentID == taskID }) {
                    return (.failed("Tiene subtareas: bórrala en Todoist."), [])
                }
                return await confirm(TaskWriteUnit(title: task.title, writes: [TaskWrite(.delete, taskID: taskID)]), task)
            }
        } catch {
            return (.failed(error.localizedDescription), [])
        }
    }

    /// What was done, written in the description of an own block that already started («Tareas hechas» or «Trabajo
    /// hecho»), on the block as Google has it now: only the description changes, so a block moved or renamed since the
    /// proposal still takes it, and several notes on one block follow each other.
    func note(_ item: ProposalItem) throws -> (ProposalItemResult, [OrganizerUndoStep]) {
        guard let id = item.blockID, let event = freshEvents().first(where: { $0.eventID == id }), event.ownedEditable,
              OrganizerPlan.isBlock(event, kind: runtime.calendar.workKind(event)) else {
            return (.failed("El bloque ya no está o no lo creó Deep Work."), [])
        }
        if let start = CalendarDates.parse(event.start), start > now() { return (.failed("El bloque aún no ha empezado."), []) }
        var fields = event
        if item.kind == .noteDone {
            guard let taskID = item.taskID, let task = tasks.item(id: taskID) else { return (.failed("La tarea ya no está."), []) }
            fields.notes = Self.notes(event.notes, adding: [DoneTask(id: taskID, title: task.title)])
        } else {
            fields.notes = Self.notes(event.notes, addingWork: [item.title ?? ""])
        }
        guard fields.notes != event.notes else { return (.applied, []) }
        let saved = try runtime.calendar.update(event, to: fields, scope: .this)
        return (.applied, [.noted(saved: saved, before: event)])
    }

    /// The description `before` had, back on the block as it was saved.
    func unnote(_ saved: CalendarEvent, _ before: CalendarEvent) throws {
        let current = freshEvents().first { $0.eventID == saved.eventID } ?? saved
        var fields = current; fields.notes = before.notes
        try runtime.calendar.update(current, to: fields, scope: .this)
    }

    /// A new day for a task; its own unstarted blocks of another day are removed, as the proposal list says. One unit:
    /// every block is checked against the version the proposal saw before anything is written; Google goes first and
    /// a later failure (another block, or a definite origin failure) reverts what was already removed.
    func setDue(_ taskID: String, day: String) async -> (ProposalItemResult, [OrganizerUndoStep]) {
        guard let task = tasks.item(id: taskID) else { return (.failed("La tarea ya no está."), []) }
        let now = now()
        let stale = freshEvents().filter { event in
            guard OrganizerPlan.taskID(url: event.url) == taskID, let start = CalendarDates.parse(event.start) else { return false }
            return start > now && RoutineDays.key(start, calendar) != day
        }
        if stale.contains(where: { ownBlock($0.eventID, in: [$0]) == nil || !unchanged($0) }) {
            return (.failed("Un bloque de la tarea cambió en Google o no lo creó Deep Work; la tarea no cambia de día."), [])
        }
        var removed: [OrganizerUndoStep] = []
        for event in stale {
            let kind = runtime.calendar.workKind(event)
            do { try runtime.calendar.delete(event); removed.append(.deleted(event, kind: kind)) }
            catch {
                let remaining = revert(removed)
                let back = remaining.isEmpty
                return (.failed("No se pudo quitar el bloque de " + (CalendarDates.parse(event.start).map(CalendarDates.text) ?? event.start)
                    + (back ? "; nada cambió." : "; revisa Google Calendar.")), remaining)
            }
        }
        let (result, unit) = await confirm(TaskWriteUnit(title: task.title, writes: [TaskWrite(.setDue(TaskDue(date: day, time: task.due?.time)), taskID: taskID)]), task)
        return finishDayChange(result, blocks: removed, unit: unit)
    }

    /// The block is still in the version the proposal was built from (unknown blocks count as changed).
    func unchanged(_ event: CalendarEvent) -> Bool { proposalVersions[event.eventID] == event.fingerprint }

    /// Applied, or left for the engine to finish on its own («a medias»): Google stays as written.
    static func reached(_ result: ProposalItemResult) -> Bool {
        switch result {
        case .applied, .waiting: true
        default: false
        }
    }

    /// Keeps calendar receipts tied to their origin unit until its retry has a definite outcome.
    func finishDayChange(_ result: ProposalItemResult, blocks: [OrganizerUndoStep], unit: [OrganizerUndoStep]) -> (ProposalItemResult, [OrganizerUndoStep]) {
        if Self.reached(result), case let .unit(id)? = unit.first {
            dayChangeSteps[id] = blocks
            if result != .applied { waitingDayChanges.insert(id) }
            return (result, [.dayChange(id)] + unit)
        }
        let remaining = revert(blocks)
        return (remaining.isEmpty ? result : .failed("No cambió el día y no se pudieron recuperar sus bloques; revisa Google Calendar."), remaining + unit)
    }

    /// A retry rejected by the origin restores Google once; undo retains only unrecovered steps.
    func reconcileDayChanges() {
        for id in waitingDayChanges {
            guard let unit = tasks.units.first(where: { $0.id == id }) else { continue }
            switch unit.status {
            case .conflict, .failed, .expired, .undone:
                dayChangeSteps[id] = revert(dayChangeSteps[id] ?? [])
                waitingDayChanges.remove(id)
            case .applied: waitingDayChanges.remove(id)
            default: break
            }
        }
    }

    /// Reverts applied calendar steps newest first and returns only those still applied, in original order.
    func revert(_ steps: [OrganizerUndoStep]) -> [OrganizerUndoStep] {
        var remaining: [OrganizerUndoStep] = []
        for step in steps.reversed() {
            do {
                switch step {
                case let .created(event): try runtime.calendar.delete(event)
                case let .edited(saved, before): try runtime.calendar.edit(saved, title: before.title, start: before.start, end: before.end)
                case let .noted(saved, before): try unnote(saved, before)
                case let .deleted(event, kind): try runtime.calendar.create(title: event.title, start: event.start, end: event.end, kind: kind, url: event.url)
                case .unit, .dayChange: remaining.append(step)
                }
            } catch { remaining.append(step) }
        }
        return remaining.reversed()
    }

    /// Two subtasks in the origin, then one block per part in the task's day's free time.
    func split(_ item: ProposalItem) async -> (ProposalItemResult, [OrganizerUndoStep]) {
        guard let taskID = item.taskID, let task = tasks.item(id: taskID) else { return (.failed("La tarea ya no está."), []) }
        let writes = item.into.map { TaskWrite(.create(title: $0.title, due: task.due, origin: task.origin, parent: taskID)) }
        var (result, steps) = await confirm(TaskWriteUnit(title: task.title, writes: writes), task)
        guard result == .applied else { return (result, steps) }
        let now = now(), today = calendar.startOfDay(for: now)
        let dayKey = task.due?.date ?? RoutineDays.key(today, calendar)
        let day = max(today, RoutineDays.date(dayKey, calendar) ?? today)
        let dayItems = OrganizerPlan.items(read(DateInterval(start: day, end: calendar.date(byAdding: .day, value: 1, to: day)!)), now: now)
        var gaps = OrganizerCapacity.gaps(items: dayItems, day: day, now: now, calendar: calendar), missing = 0
        for (part, write) in zip(item.into, writes) {
            let length = TimeInterval(part.minutes * 60)
            guard let index = gaps.firstIndex(where: { $0.duration >= length }) else { missing += 1; continue }
            let start = gaps[index].start, end = start.addingTimeInterval(length)
            do {
                let saved = try runtime.calendar.create(title: part.title, start: CalendarDates.text(start), end: CalendarDates.text(end),
                    kind: "deep", url: OrganizerPlan.blockURL(taskID: write.taskID))
                steps.append(.created(saved))
                gaps[index] = DateInterval(start: end, end: max(end, gaps[index].end))
            } catch { missing += 1 }
        }
        if missing > 0 { result = .failed("Subtareas creadas; sin hueco para \(missing == 1 ? "1 bloque" : "\(missing) bloques").") }
        return (result, steps)
    }

    func confirm(_ unit: TaskWriteUnit, _ task: TaskItem) async -> (ProposalItemResult, [OrganizerUndoStep]) {
        await confirm(unit, source: OrganizerText.source(task))
    }

    /// One engine unit, reported as the list's per-item result.
    func confirm(_ unit: TaskWriteUnit, source: String) async -> (ProposalItemResult, [OrganizerUndoStep]) {
        guard let stored = await tasks.confirm(unit) else { return (.failed("No se guardó en \(source)."), []) }
        let steps: [OrganizerUndoStep] = [.unit(stored.id)]
        switch stored.status {
        case .applied: return (.applied, steps)
        case .pending, .partial, .waiting: return (.waiting(on: source), steps)
        case .conflict: return (.failed("Cambió en \(source); revisa la tarea."), steps)
        case .expired: return (.failed("La hora ya pasó; no se envió."), steps)
        case .uncertain, .unconfirmed: return (.failed("No se sabe si llegó a \(source); revisa Estados."), steps)
        default:
            let gone = stored.writes.contains { if case let .failed(message) = $0.state { message == "deleted" } else { false } }
            return (.failed(gone ? "Ya no existe en \(source)." : "No se guardó en \(source)."), steps)
        }
    }

    /// Today's items as they would be with the ticked changes: proposed blocks count as busy and a moved or removed
    /// block no longer holds its old time. Only what overlaps `day` counts. Nil while no ticked change touches that day.
    func todayWithProposal(_ today: [PlannerItem], day: DateInterval) -> [PlannerItem]? {
        let shown = proposalItems()
        guard let proposal = composer.proposals.proposal, screen.aiOpen, composer.proposals.saving == .editing else { return nil }
        let checked = composer.proposals.checked
        let freed = Set(proposal.items.filter { checked.contains($0.id) && [.moveBlock, .deleteOwnBlock].contains($0.kind) }.compactMap(\.blockID))
        let added = shown.filter { $0.end > day.start && $0.start < day.end }
        let kept = today.filter { !freed.contains($0.id) }
        guard !added.isEmpty || kept.count != today.count else { return nil }
        return kept + added.map { var item = $0; item.kind = .block; return item }
    }

    /// Dashed planner outlines of the ticked changes with a time, while they are still being decided.
    func proposalItems() -> [PlannerItem] {
        guard screen.aiOpen, composer.proposals.saving == .editing, let proposal = composer.proposals.proposal else { return [] }
        let checked = composer.proposals.checked
        return proposal.items.filter { checked.contains($0.id) }.compactMap { item in
            guard let start = item.start, let end = item.end else { return nil }
            let title = (item.taskID.flatMap { tasks.item(id: $0)?.title } ?? item.title ?? item.summary) + proposal.part(item)
            return PlannerItem(id: "proposal:" + item.id, kind: .proposal, title: title, start: start, end: end, editable: true, taskID: item.taskID)
        }
    }

    /// A proposed block dragged or resized in the calendar: the list takes the new time, or the block goes back with
    /// the reason when it no longer fits there.
    func moveProposal(_ id: String, start: Date, end: Date) {
        if let rejection = composer.proposals.move(String(id.dropFirst("proposal:".count)), start: start, end: end) {
            shell?.notify("No se puede mover ahí: " + rejection.reason + ".")
        }
        render()
    }
}

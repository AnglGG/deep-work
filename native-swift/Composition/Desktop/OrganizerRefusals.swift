import CalendarDomain
import Foundation
import PlannerUI
import SyncDomain
import TasksAdapter
import TasksDomain

/// The list of a block that a change alters or takes away, as it was: it never goes to Google, that may still say no after the app has been closed.
struct HeldList: Codable, Equatable {
    var event: String, before: [BlockTask]?, day: String?, after: [BlockTask]?, at: Date
    /// Google said no: the list has gone back, and a block that was to go is still there.
    var refused: Bool?
}

/// What was refused with nobody waiting for the answer any more: Google's «no» after the app was closed and opened again, and the late one of an
/// order of the Mac itself (Claude's). It stays on disk until Ángel has read it here. An iPhone's goes to the iPhone, that says it.
extension DesktopOrganizer {
    /// `old`: the notice there was the last time, that has been read by now and can go.
    func tellRefusals(over old: String = "") {
        let looking = shell?.windowVisible == true && shell?.applicationActive == true
        for refusal in runtime.calendar.refusals {
            // Said this very moment by whoever asked for it, and he is here.
            if refusal.live, !looking { missedRefusals.insert(refusal.id) }
            if refusal.live, looking, !missedRefusals.contains(refusal.id), !written.contains(refusal.id) { runtime.calendar.keepRefusal(refusal.id, for: []); continue }
            for copy in refusal.copies { keep(refusal.event.eventID, insteadOf: copy) }
            if refusal.change == .remove, refusal.steps.contains("") { comeBack(refusal.event) }
            if refusal.steps != [""] { sendBack(refusal) } else if done(refusal) { runtime.calendar.keepRefusal(refusal.id, for: []) }
        }
        guard !tellingRefusal, let shell, shell.windowVisible, shell.applicationActive else { return }
        let today = calendar.startOfDay(for: now()), late = sync?.desk.unheard, refusal = late == nil ? runtime.calendar.refusals.first(where: { $0.steps == [""] && toldToday[$0.id] != today }) : nil
        let unit = late == nil && refusal == nil ? tasks.refused.first(where: { !repairingUnits.contains($0.id) }) : nil
        guard let text = late.map({ Self.words(order: $0.order, title: $0.title, reason: $0.reason) }) ?? refusal.map({ Self.words($0, when: sinceText) }) ?? unit.map(words) else { return }
        tellingRefusal = true
        let free = shell.notice.isEmpty || shell.notice == text || shell.notice == old && !shell.offers
        let wrote = refusal.flatMap(rewritten) != nil
        if free, let refusal, wrote {
            shell.offer(text, button: "Volver a lo que escribí", seconds: refusalSeconds + 2) { [weak self] in self?.takeBack(refusal) }
        } else if free, let refusal, retry(refusal) != nil {
            shell.offer(text, button: "Reintentar", seconds: refusalSeconds + 2) { [weak self] in self?.askAgain(refusal) }
        } else if free, let unit, unit.status != .unconfirmed, OrganizerTasks.isMissingDeepWorkIDCreate(unit), Self.creation(unit) != nil {
            shell.offer(text, button: "Añadir columna y reintentar", seconds: refusalSeconds + 2) { [weak self] in self?.addColumnAndRetry(unit) }
        } else if free, let unit, unit.status != .unconfirmed, Self.creation(unit) != nil {
            shell.offer(text, button: "Reintentar", seconds: refusalSeconds + 2) { [weak self] in self?.makeAgain(unit) }
        } else if free { shell.notify(text, expiresAfter: refusalSeconds + 2) }
        let shown = shell.notice
        DispatchQueue.main.asyncAfter(deadline: .now() + refusalSeconds) { [weak self] in
            guard let self, let shell = self.shell else { return }
            tellingRefusal = false
            // Read: it was in front of Ángel all this time. Otherwise it is said again when he is back.
            if free, shell.notice == text, shell.windowVisible, shell.applicationActive {
                if let late { sync?.desk.heard(late.order) } else if let refusal {
                    // What he wrote is only here: it stays until he takes it, and is said once a day.
                    if wrote { toldToday[refusal.id] = today } else { runtime.calendar.keepRefusal(refusal.id, for: []) }
                } else if let unit { tasks.heard(unit.id) }
                shell.notify("")
            }
            tellRefusals(over: shown)
        }
    }

    /// Returns the create payload ONLY when no remote `originID` was ever confirmed (preventing duplicate POSTs).
    static func creation(_ unit: TaskWriteUnit) -> (title: String, due: TaskDue?, origin: TaskOrigin, place: String?, link: String?, repeats: String?)? {
        unit.writes.lazy.compactMap { write in
            guard write.originID == nil,
                  case let .create(title, due, origin, _, place, link, repeats) = write.change else { return nil }
            return (title, due, origin, place, link, repeats)
        }.first
    }
    /// «Todoist no creó «Llamar al gestor»: …», of what its list refused after he had been told that it waited.
    private func words(_ unit: TaskWriteUnit) -> String {
        let made = unit.writes.lazy.compactMap { write -> TaskOrigin? in if case let .create(_, _, origin, _, _, _, _) = write.change { origin } else { nil } }.first
        let source = made.map { OrganizerText.source(origin: $0) } ?? unit.writes.first.flatMap { tasks.known(id: $0.taskID) }.map(OrganizerText.source) ?? "Su lista"
        // It may be there: it is not said that it is not.
        if unit.status == .unconfirmed { return "«\(unit.title)»: \(Self.refusal(unit, source: source) ?? "")." }
        return "\(source) no \(made == nil ? "guardó el cambio de" : "creó") «\(unit.title)»: \(Self.refusal(unit, source: source) ?? "no lo aceptó")."
    }
    /// «Añadir columna y reintentar»: explicitly authorized by Ángel's click to add «Deep Work id» in Notion, then retries.
    /// Marks the refusal heard and in-flight BEFORE awaiting PATCH so slow requests can never re-offer and duplicate.
    func addColumnAndRetry(_ unit: TaskWriteUnit) {
        guard !repairingUnits.contains(unit.id), let made = Self.creation(unit), case let .notion(_, database) = made.origin else { return }
        guard let notion = services.sources.compactMap({ $0 as? NotionSource }).first(where: { $0.handles(made.origin) }) else {
            shell?.notify("Notion no está conectado para esa base.", expiresAfter: 8)
            return
        }
        let sourceName = OrganizerText.source(origin: made.origin)
        let savedMeta = tasks.retryMeta(for: unit.id)
        repairingUnits.insert(unit.id)
        tasks.heard(unit.id)
        Task { [weak self] in
            defer { self?.repairingUnits.remove(unit.id) }
            do {
                try await notion.addDeepWorkID(for: database)
                guard let self else { return }
                makeAgain(unit, preserved: savedMeta)
            } catch {
                guard let self else { return }
                tasks.rememberRetry(unit.id, priority: savedMeta?.priority, minutes: savedMeta?.minutes)
                tasks.watch([unit.id])
                let reason: String = switch error as? TaskSourceError {
                case let .rejected(status, message): status > 0 ? "\(status) \(message)" : message
                case let .retryable(status, _): "\(status) unavailable"
                case let other?: other.reason
                case nil: String(describing: error)
                }
                shell?.notify("\(sourceName) no permitió añadir «Deep Work id»: \(Self.readable(reason, source: sourceName)).", expiresAfter: 10)
            }
        }
    }
    /// «Reintentar»: the same task, with the priority and the length that were going behind it.
    private func makeAgain(_ unit: TaskWriteUnit, preserved: OrganizerTasks.RetryMeta? = nil) {
        guard let made = Self.creation(unit) else { return }
        let meta = preserved ?? tasks.retryMeta(for: unit.id)
        tasks.heard(unit.id)
        var priority = meta?.priority, minutes = meta?.minutes
        for change in tasks.units.filter({ $0.dependsOn.contains(unit.id) }).flatMap(\.writes).map(\.change) {
            switch change {
            case let .setPriority(value) where priority == nil: priority = value
            case let .setEstimate(value) where minutes == nil: minutes = value
            default: break
            }
        }
        let making = createTask(title: made.title, due: made.due, origin: made.origin, minutes: minutes, place: made.place, priority: priority, link: made.link, repeats: made.repeats); render()
        Task { _ = await making.value; render() }
    }

    /// Its order goes back whole and is told as any late refusal (`SyncDesk.refuse`); one nobody remembers is told here as a gesture of his.
    private func sendBack(_ refusal: CalendarRefusal) {
        guard stateLoaded, tasks.refreshedAt != nil else { return }
        let asked = refusal.steps.filter { !$0.isEmpty }, desk = try? orders().desk
        // The newest first: each finds the list as it left it.
        for step in asked.reversed() { putListBack(step) }
        let unknown = asked.filter { step in (try? desk?.refuse(CalendarAsker.order(step), reason: refusal.reason, back: step.hasSuffix("/back"))) != true }
        runtime.calendar.keepRefusal(refusal.id, for: unknown.isEmpty && !refusal.steps.contains("") ? [] : [""])
        if let sync { Task { await sync.desk.sync() } }
    }
    /// A block Ángel took away and Google kept: with the tasks it had, as when Google says no with the app open.
    private func comeBack(_ event: CalendarEvent) {
        guard let held = state.held[event.eventID], held.refused != true, let start = CalendarDates.parse(event.start),
              read(visibleRange(mode: .day, anchor: start)).events.contains(where: { $0.eventID == event.eventID }) else { return }
        putListBack(event.eventID)
    }
    /// Google kept `original`, so the block that was bringing it back was not made: what was put in that one is of the first. Harmless to repeat.
    func keep(_ original: String, insteadOf copy: String) {
        let mine = state.held.filter { $0.value.event == original && $0.value.refused != true }
        // Once for each copy: the refusal is looked at in every render until it is read, and by then the list may be another change's.
        guard state.held[copy]?.refused != true, !mine.isEmpty || state.blockTasks[copy] != nil else { return }
        state.held[copy] = HeldList(event: copy, before: nil, day: nil, after: nil, at: now(), refused: true)
        mine.keys.forEach { state.held[$0]!.refused = true }
        state.blockTasks[original] = state.blockTasks.removeValue(forKey: copy) ?? (mine.values.contains { $0.before != nil } ? [] : nil)
        if let day = state.blockDays.removeValue(forKey: copy) { state.blockDays[original] = day }
        googleCache.removeAll { $0.eventID == copy }
        saveState(); renderSoon()
    }
    /// Before `event`'s list changes to `after` along with something Google has to accept. Whoever changes it saves the state.
    func hold(_ key: String, _ event: String, after: [BlockTask]?) {
        state.held = state.held.filter { $0.value.at > now().addingTimeInterval(-30 * 86400) }
        state.held[key] = HeldList(event: event, before: state.blockTasks[event], day: state.blockDays[event], after: after, at: now())
    }
    /// Google did not accept it: the list goes back too, unless somebody has changed it since.
    func putListBack(_ key: String) {
        guard let held = state.held[key], held.refused != true else { return }
        state.held[key]!.refused = true
        let there = state.blockTasks[held.event] ?? []
        if there.map(\.taskID) == (held.after ?? []).map(\.taskID) {
            // One done meanwhile is still done.
            state.blockTasks[held.event] = held.before.map { list in list.map { task in there.first { $0.taskID == task.taskID } ?? task } }
            state.blockDays[held.event] = held.day
        }
        saveState(); renderSoon()
    }

    private static func moved(_ refusal: CalendarRefusal) -> Bool {
        // The hours a session gave its block were worked, not asked for.
        guard refusal.change == .change, !refusal.event.isSegment, let before = refusal.before else { return false }
        return !same(before.start, refusal.event.start) || !same(before.end, refusal.event.end)
    }
    static func words(_ refusal: CalendarRefusal, when: (Date) -> String) -> String {
        let verb = switch refusal.change { case .create: "creó"; case .change: moved(refusal) ? "movió" : "cambió"; case .remove: "quitó" }
        let title = refusal.before?.title ?? refusal.event.title, hour = CalendarDates.parse(refusal.event.start).map { " (" + when($0) + ")" } ?? ""
        return "Google no \(verb) «\(title)»\(hour): \(refusal.reason)"
    }
    static func words(order: String, title: String, reason: String) -> String {
        "\(order.contains("-u") ? "No se ha podido deshacer" : "No se ha guardado") «\(title.isEmpty ? "Sin título" : title)»: \(reason)" + (reason.hasSuffix(".") ? "" : ".")
    }
    /// The hours he asked for, while the block is still at the ones it had: moved since, here or in Google, the last ones stand.
    private func retry(_ refusal: CalendarRefusal) -> PlannerRearrangement? {
        guard Self.moved(refusal), let before = refusal.before, !before.recurrent, let day = CalendarDates.parse(before.start),
              let start = CalendarDates.parse(refusal.event.start), let end = CalendarDates.parse(refusal.event.end) else { return nil }
        // Its day may not have been looked at since the app opened.
        let there = read(visibleRange(mode: .day, anchor: day))
        guard !there.stale, there.worked[before.eventID] == nil, let block = there.events.first(where: { $0.eventID == before.eventID && $0.ownedEditable }),
              Self.same(block.start, before.start), Self.same(block.end, before.end) else { return nil }
        return PlannerRearrangement(block: .init(id: before.eventID, start: start, end: end))
    }
    /// «Reintentar»: looked at again, for the notice may have been there a while.
    private func askAgain(_ refusal: CalendarRefusal) {
        runtime.calendar.keepRefusal(refusal.id, for: [])
        if let move = retry(refusal) { rearrange(move) }
        else { shell?.notify("«\(refusal.before?.title ?? refusal.event.title)» ha cambiado después: se queda como está.", expiresAfter: 8) }
    }
}

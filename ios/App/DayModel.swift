import DayDomain
import Observation
import PhoneCore
import TasksDomain
import SwiftUI
import WidgetKit

/// The way into the agenda. While it cannot be read there is no `DayModel`, so there is no day to draw: neither empty nor free.
@MainActor final class Opening: Observable {
    static let shared = Opening()
    @Shown private(set) var model: DayModel?
    func open() {
        guard model == nil else { return }
        model = DayModel(store: Place.store); model?.bringPlan()
        if Place.cloud != nil, let model { Task { await model.subscribe() } }
    }
    func wake() { open(); model?.wake() }
    /// Something done outside the app, or answering a notice, goes to the Mac now: iOS may stop the app before the task begins.
    @discardableResult func deliver() -> Task<Void, Never> {
        open()
        let time = Moment()
        return Task { await model?.synced(); time.over() }
    }
}

/// What the screen shows and every action on it. The rules are in PhoneCore; this only applies them and saves.
/// What a view reads is `@Shown`, never `@Observable`: that one may leave it drawn a change behind.
@MainActor final class DayModel: Observable, Equatable {
    /// `Opening` keeps it in a `@Shown`, which asks whether it is still the same one.
    nonisolated static func == (a: DayModel, b: DayModel) -> Bool { a === b }

    enum Tab: Hashable { case day, tasks, search, capture }
    enum Sheet: Identifiable, Hashable { case capture, task(String), later(String), free(String), plan; var id: Self { self } }
    struct Toast: Equatable { var id = UUID(); var text: String; var undo: AgendaUndo? }

    private let store: AgendaStore
    private var connection: Connection?
    /// What the Mac could not do. Shown until answered: what was written is in there.
    @Shown private(set) var failures: [Connection.Failure] = []

    /// Why the day may not be what the Mac has.
    var trouble: String? { problem ?? (saved.alone == true ? "Aún no ha llegado nada del Mac" : nil) }
    @Shown private var problem: String?
    /// Why something changed here is not done yet on the Mac, while it waits.
    @Shown private(set) var waiting: String?

    @Shown private(set) var saved: Agenda
    /// While a finger holds a block: how the day would stay.
    @Shown private(set) var draft: Agenda?
    @Shown private(set) var held: String?
    @Shown private(set) var now: Date
    @Shown private(set) var toast: Toast?
    @Shown var tab: Tab = .day
    @Shown var sheet: Sheet?
    /// What is being written down, kept from the first letter (`typed`), and what was a moment ago.
    @Shown var session = CaptureSession()
    @Shown private var recents: [CaptureSession.Made] = []
    var recent: [CaptureSession.Made] { recents.filter { one in !session.made.contains { $0.id == one.id } && (saved.task(one.id)?.done == false || saved.block(one.id) != nil || saved.reminders.contains { $0.id == one.id }) } }
    /// `backs`: how each thing written now is taken back. `dropped`: the line that was left without writing it down.
    private var backs: [String: JottedUndo] = [:], dropped: AgendaUndo?
    /// What each save of this time did, and only that: the Mac may change other things while one writes.
    private var steps: [JottedUndo] = []
    private var without: Agenda { JottedUndo.without(session.ids, steps, in: saved) }
    private var began: Agenda?, left: Date?, forgets: Task<Void, Never>?, goodbye: Task<Void, Never>?
    /// The system's undo: shaking the phone, or three fingers to the left.
    weak var system: UndoManager?
    /// The block being made or edited, while its panel is open.
    @Shown var plan: BlockPlan?
    /// What is being written in its «Tarea nueva», and why it could not be saved.
    @Shown var planText = ""
    @Shown private(set) var planProblem: String?
    /// As the sheet was opened.
    @Shown private var opened: BlockPlan?
    /// The one that could not be saved: once it is another, why no longer holds.
    @Shown private var failed: BlockPlan?
    private struct PlanDraft: Codable { var plan: BlockPlan, opened: BlockPlan, text: String }
    private static let planKey = "ficha"
    @Shown var day: Day
    /// Asks the hours to scroll there.
    @Shown private(set) var target: Target?
    struct Target: Equatable { var id = UUID(); var day: Day; var hour: Double; var animated = true }

    var agenda: Agenda { var agenda = draft ?? saved; agenda.people = people; return agenda }
    /// The birthdays of his contacts, in memory only. `offersPeople`: he has not been asked yet.
    @Shown private var people: [Reminder] = []
    @Shown private(set) var offersPeople = ContactDates.offered
    func answerPeople(_ yes: Bool) {
        if !yes { ContactDates.wanted = false; offersPeople = false; return }
        Task { await ContactDates.allow(); offersPeople = false; await readPeople(); guard ContactDates.allowed else { return }; await Notices.shared.needed()
            if await Notices.shared.silent { say("Los avisos están apagados: enciéndelos en Ajustes", undo: nil) } }
    }
    private func readPeople() async { if let read = await ContactDates.read(), read != people { people = read }; await Notices.shared.schedule() }
    /// Completed and kept, but still drawn in its place with its tick for a moment, so one sees which it was.
    @Shown private(set) var leaving: Set<String> = []
    /// What the lists draw: as it is, with those still where they were.
    var drawn: Agenda {
        guard !leaving.isEmpty else { return agenda }
        var drawn = agenda; for id in leaving { drawn.complete(id, false) }; return drawn
    }
    #if DEBUG || MEDIR
    /// `-despedida 8`: long enough for a flow to close the app meanwhile.
    private static let farewell = UserDefaults.standard.object(forKey: "despedida") == nil ? 0.6 : UserDefaults.standard.double(forKey: "despedida")
    #else
    private static let farewell = 0.6
    #endif
    var today: Day { Day(now, calendar) }
    /// The time of now is written over this one in the column of hours, which leaves it out.
    func nowCovers(_ date: Date) -> Bool { abs(date.timeIntervalSince(now)) < 21 * 60 && Day(date, calendar) == today }
    let calendar = Place.calendar
    private var lastSync = Date.distantPast
    private var ticking: Task<Void, Never>?
    private var hiding: Task<Void, Never>?

    /// nil if the agenda could not be read.
    init?(store: AgendaStore) {
        let now = Place.now
        guard let saved = try? store.opened(now: now, Place.calendar) else { return nil }
        self.store = store; self.saved = saved; self.now = now; day = Day(now, Place.calendar)
        connect()
        // Written by another process (Compartir) with this one asleep: it leaves as soon as it wakes.
        Place.listen { [weak self] in guard let self else { return }; let was = saved; reload(); if saved != was { sync() } }
    }

    /// What the last time left known is said from the first frame. Without its files (no room to write them) it is tried again.
    private func connect() {
        if connection == nil {
            connection = try? Connection(store: store, container: Place.cloud, folder: .applicationSupportDirectory.appendingPathComponent("Sync"), calendar: Place.calendar) { Place.now }
        }
        failures = connection?.failures ?? []
        // What is waiting for the Mac cannot be read: nothing would leave, and nobody would say it.
        problem = connection == nil ? "Lo que haces aquí no está saliendo hacia el Mac: cierra Deep Work y ábrelo otra vez, o libera espacio" : connection?.trouble
        waiting = connection?.waiting
        known = connection?.lastDay ?? known
    }

    // MARK: Clock and file

    func wake() {
        let before = today; now = Place.now
        if day == before { day = today }
        connection?.looked()
        reload(); tick()
        Task { await readPeople() }
        for one in Sense.waiting where reading[one.id] == nil { if saved.task(one.id)?.done == false || saved.block(one.id) != nil { understand(one.id, one.line) } else { Sense.forget(one.id) } }
        sync()
    }
    private func sync() {
        // What is being read goes out once it is known what it is: as he said it, it would be written in his lists and taken away again.
        if let since = reading.values.min(), since.timeIntervalSinceNow > -12 { return }
        Task { await synced() }
    }
    /// It asks the system for a moment more: what is written just before leaving the app still goes out.
    func synced() async {
        lastSync = .now
        let time = Moment(); defer { time.over() }
        let was = saved
        connect(); await connection?.sync()
        connect(); reload()
        // What came from the Mac reaches the widgets too: without it they would go on asking to open the app.
        if saved != was { WidgetCenter.shared.reloadAllTimelines() }
        await Notices.shared.schedule()
    }
    func subscribe() async { await connection?.subscribe() }
    func answer(_ failure: Connection.Failure, retry: Bool) {
        if connection?.answer(failure, retry: retry) == false { say("No se ha podido guardar", undo: nil) }; sync()
    }
    private func tick() {
        ticking?.cancel()
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let next = [saved.running(at: now)?.end, saved.blocks.map(\.start).filter { [now] in $0 > now }.min(), today.end(calendar)].compactMap { $0 }.min() ?? .distantFuture
                try? await Task.sleep(for: .seconds(max(0.2, min(10, next.timeIntervalSince(Place.now) + 0.05))))
                if Task.isCancelled { return }
                let was = saved.running(at: now)?.id, before = today
                together {
                    self.now = Place.now; waiting = connection?.waiting
                    // Midnight with the app open: who was looking at today goes on looking at today.
                    if day == before { day = today }
                }
                // The Mac's notice may not come.
                if lastSync.timeIntervalSinceNow < -60 { sync() }
                if was != nil, saved.running(at: now) == nil { Haptic.close(); reload() }
            }
        }
    }
    private func reload() {
        // Not read now, or begun again from nothing: what was known stays on the screen until the next sync puts it back.
        if let fresh = try? store.opened(now: Place.now, calendar), fresh != saved, fresh.lost != true || saved.lost == true {
            together { now = Place.now; saved = fresh }
        }
        if sheet != .capture { recover() }
        if Place.shared?.bool(forKey: "apuntar") == true { Place.shared?.removeObject(forKey: "apuntar"); openCapture() }
        let agenda = saved; Task { await BlockActivity.sync(agenda) }
    }
    /// Every change goes through here: disk first, then the screen, the lock screen and the notifications.
    @discardableResult private func change(_ text: @autoclosure () -> String? = nil, undoable: Bool = true, animation: Animation?? = .none, letGo: Bool = false, failed: String = "No se ha podido guardar", _ body: (inout Agenda) -> Void) -> Bool {
        var before = saved, result: Agenda?, said: String?
        together(animation ?? Move.smooth) {
            now = Place.now
            result = try? store.update { $0.settle(now: now, calendar); before = $0; body(&$0) }
            if let result { saved = result; said = text() }
            // Not saved: it goes back to where it was, never drawn where it is not. A block still under a finger goes on under it.
            draft = nil; if letGo { held = nil }
            // A change that says nothing takes the last notice with it: its «Deshacer» would not be about this.
            if undoable, said == nil, let result, result != before { toast = nil }
        }
        guard let result else { say(failed, undo: nil); return false }
        if let said { say(said, undo: undoable && result != before ? AgendaUndo(before: before, after: result) : nil) }
        if result != before { published(result) }
        return true
    }
    /// All of it is there before any view hears of it, and they hear of it with that animation.
    private func together(_ body: () -> Void) { together(Move.smooth, body) }
    private func together(_ animation: Animation?, _ body: () -> Void) { Telling.together({ tell in withAnimation(animation) { tell() } }, body) }
    private func published(_ agenda: Agenda) {
        Task { await BlockActivity.sync(agenda); await Notices.shared.schedule() }
        Place.changed(); sync(); tick()
        // Something said to Siri or shared, with a date.
        if Place.shared?.bool(forKey: "avisar") == true { Place.shared?.removeObject(forKey: "avisar"); askForNotices() }
    }

    // MARK: Notice

    func say(_ text: String, undo: AgendaUndo?) {
        withAnimation(Move.entry) { toast = Toast(text: text, undo: undo) }
        if let undo { system?.registerUndo(withTarget: self) { model in MainActor.assumeIsolated { model.undo(undo) } }; system?.setActionName(text) }
        AccessibilityNotification.Announcement(text).post()
        hiding?.cancel()
        hiding = Task { try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 30 : 15)); if !Task.isCancelled { withAnimation(Move.smooth) { toast = nil } } }
    }
    func undo() {
        guard let undo = toast?.undo else { return }
        if system?.canUndo == true { system?.undo() } else { self.undo(undo) }
    }
    private func undo(_ undo: AgendaUndo) {
        hiding?.cancel()
        var stays: String?
        together { toast = nil; leaving = []; change(stays, undoable: false) { stays = undo.apply(to: &$0, now: now) } }
        Haptic.settle()
    }

    // MARK: Day

    func blocks(_ day: Day) -> [Block] { agenda.blocks(on: day, calendar) }
    var gaps: [DateInterval] { gaps(day) }
    func gaps(_ day: Day) -> [DateInterval] { held == nil ? agenda.gaps(on: day, now: now, calendar) : [] }
    /// The next one to start, when nothing is running: it can be started ahead of its hour.
    var next: String? { saved.running(at: now) == nil ? saved.blocks(on: today, calendar).first { [.planned, .due].contains($0.phase(at: now)) }?.id : nil }
    func show(_ day: Day) {
        Haptic.pick(light: true)
        // The title and the page change at once: animating the day, the new title came in cut, and the hours slid while the page did.
        let same = day == self.day
        together(nil) { self.day = day; target = Target(day: day, hour: opening(day), animated: same) }
        // A new block follows to that day, at the same hour or the first free one.
        if sheet == .plan, let old = plan, old.id == nil {
            let same = day.at(minutes: Int((old.start.hour * 60).rounded()), calendar)
            plan?.start = gaps.contains { $0.start <= same && $0.end > same } ? same : gaps.first?.start ?? same
            scroll(to: plan!.start)
        }
    }
    func scroll(to date: Date, animated: Bool = true) { target = Target(day: Day(date, calendar), hour: date.hour, animated: animated) }
    /// Now, or where that day begins: never where another day was left.
    func opening(_ day: Day) -> Double { day == today ? now.hour - 98 / 62 : min(8, blocks(day).first?.start.hour ?? 8) - 0.2 }

    // MARK: Moving

    func hold(_ id: String) { together(nil) { held = id; draft = saved }; Haptic.pick() }
    func drag(_ id: String, start: Date? = nil, end: Date? = nil) {
        var copy = saved
        let fits = start.map { copy.move(id, to: $0, now: now, calendar) } ?? end.map { copy.resize(id, to: $0, now: now, calendar) } ?? nil
        if fits != nil, copy != draft { withAnimation(Move.smooth) { draft = copy } }
    }
    func drop(_ id: String, start: Date? = nil, end: Date? = nil) {
        guard start != nil || end != nil, draft != saved else { return cancelHold() }
        move(id, start: start, end: end, letGo: true)
    }
    func cancelHold() { together { held = nil; draft = nil } }
    /// The whole move at once: a drop, or a VoiceOver action.
    func move(_ id: String, start: Date? = nil, end: Date? = nil, letGo: Bool = false) {
        var others: Int?, pushed: String?
        let old = saved.block(id)
        func said() -> String {
            guard others != nil, let new = saved.block(id) else { return "Ahí no cabe" }
            if new.start == old?.start, new.end == old?.end { return "No se puede mover ahí" }
            return pushed ?? (start == nil ? "Hasta las \(new.end.clock)" : "A las \(new.start.clock)")
        }
        change(said(), letGo: letGo) { a in
            let before = a; defer { pushed = a.taken(id, since: before, now: now, calendar) ?? a.pushed(since: before, by: id, calendar) }
            if let start { others = a.move(id, to: start, now: now, calendar) } else if let end { others = a.resize(id, to: end, now: now, calendar) }
        }
        Haptic.settle()
        if saved.block(id)?.start != old?.start { askForNotices(for: id) }
    }

    // MARK: Measuring

    /// What it pushes, or comes over, is said. Without «Deshacer»: the blocks would go back, not the session the Mac already has.
    func start(_ id: String) {
        close(); var others: String?
        let kept = change(others, undoable: false) { let before = $0; $0.start(id, now: now, calendar); others = $0.pushed(since: before, by: id, calendar) }
        if kept, others == nil { toast = nil }
        Haptic.settle(); askIfAhead()
    }
    func correctTime(_ id: String, _ part: WorkStretch, _ start: Date, _ end: Date?) {
        var valid = false
        change(valid ? "Tiempo corregido" : "Comprueba las horas del tramo") {
            valid = $0.correctTime(id, part, start: start, end: end, now: now)
        }
    }

    func describePause(_ id: String, _ pause: Pause, _ name: String, _ register: Bool) {
        change(register ? "Registro enviado al Mac" : "Pausa guardada", undoable: !register) {
            $0.describePause(id, start: pause.start, name: name, register: register)
        }
    }
    func togglePause() {
        let running = saved.running(at: now), paused = running?.openPause != nil
        var others: String?
        let kept = change(others, undoable: false) { a in
            let before = a
            if paused { a.resume(now: now, calendar); others = running.flatMap { a.pushed(since: before, by: $0.id, calendar) } } else { a.pause(now: now, calendar) }
        }
        if kept, others == nil { toast = nil }
        Haptic.pick(light: true)
    }
    /// What was not done is back in the list, and it is said.
    private func left(_ block: Block) -> String {
        let n = block.tasks.compactMap { saved.task($0) }.count { !$0.done }
        return n == 0 ? "" : n == 1 ? ". Queda 1 tarea" : ". Quedan \(n) tareas"
    }
    func finish() {
        close(); var ended: Block?
        change(ended.map { "\($0.title), \(Spanish.duration($0.workedTime(at: now)))" + left($0) }) { ended = $0.finish(now: now, calendar) }
        Haptic.close(); askIfAhead()
    }
    func extend(_ block: Block) { move(block.id, end: block.projectedEnd(at: now).addingTimeInterval(900)) }
    func didIt(_ id: String) { close(); change("Bloque registrado") { $0.didIt(id) }; Haptic.close() }
    /// To the hour its button said; if that was taken meanwhile nothing moves, and the button says the new one.
    func moveLater(_ id: String, to start: Date) {
        close(); var went = false
        change(went ? saved.block(id).map { "\(when($0)), \($0.title)" } : "Ese hueco ya no está libre") { went = $0.moveLater(id, to: start, now: now, calendar) }
        Haptic.settle()
        if went { askForNotices(for: id) }
    }
    func toList(_ block: Block) { close(); change("En la lista") { $0.sendToList(block.id, due: block.tasks.isEmpty ? day : nil) } }
    func remove(_ block: Block) { dropPlan(); close(); change("Quitado") { $0.removeBlock(block.id) } }
    func step(_ task: TaskEntry) { change { $0.complete(task.id, !task.done) }; Haptic.complete() }

    // MARK: List

    var pending: [TaskEntry] { agenda.pending(at: now) }
    /// The same for the list, with what is leaving it.
    var listed: [TaskEntry] { drawn.pending(at: now) }
    /// The same, by where each one stands.
    var board: [TaskBucket: [TaskEntry]] { drawn.board(at: now, calendar) }
    /// What is ahead in his calendar that takes days, for what there is to do.
    var plans: [Reminder] { agenda.plans(from: today) }
    func put(_ task: TaskEntry, in plan: Reminder?) {
        if sheet == .later(task.id) { close() }
        guard agenda.plan(of: task.id)?.id != plan?.id else { return }
        change(plan.map { "Para " + $0.title } ?? "Ya no es para nada en concreto") { $0.put(task.id, in: plan?.id) }; Haptic.settle(); askForNotices()
    }
    /// The one a day is for: with something left before one only to be known, and then the shortest.
    func plan(on day: Day) -> Reminder? {
        let own = agenda.plans(from: min(day, today)).filter { $0.takes(day) }
        guard own.count > 1 else { return own.first }
        let keys = own.map { (agenda.pending($0, at: now).isEmpty ? 1 : 0, $0.last.days(since: $0.day, calendar)) }
        return own.indices.min { keys[$0] < keys[$1] }.map { own[$0] }
    }
    func remove(plan: Reminder) { change("Quitado: \(plan.title)") { $0.removePlan(plan.id) } }
    /// Late or for today.
    var urgent: Int { pending.count { $0.due.map { $0 <= today } ?? false } }
    func openTask(_ id: String) { Haptic.pick(light: true); sheet = .task(id) }
    func openFree(_ id: String) { Haptic.pick(light: true); sheet = .free(id) }
    /// «Sin asignar» instead of his own, and its Backlog open.
    @Shown var showsFree = false
    @Shown var backlogOpen = false
    func take(_ one: FreeTask) {
        if sheet == .free(one.id) { close() }
        change(one.backlog ? "Asignada a ti, fuera del Backlog" : "Asignada a ti") { $0.take(one.id) }; Haptic.complete()
    }
    func close() { sheet = nil }
    /// The sheet is gone, by the finger or by a button.
    func closed() {
        guard sheet == nil else { return }
        finishCapture()
        // Something else took its place (a notice, «Apuntar»): what was written is still to be saved or thrown away.
        if planTouched { return sheet = .plan }
        if plan?.id != nil { askIfAhead() }
        // The day behind went along with a day that was not saved: back to where the block is.
        let block = plan?.id.flatMap { saved.block($0) }
        together(nil) { if let came { day = block.map { Day($0.start, calendar) } ?? came }; plan = nil }
        came = nil
    }
    /// The day the block's sheet was opened on, once another is chosen in it. Never drawn.
    private var came: Day?
    /// Up to where a block can be taken: the days the Mac knows.
    var lastDay: Day { max(today, known ?? today.adding(13, calendar)) }
    @Shown private var known: Day?
    /// The hours behind follow the day chosen, to see where it falls.
    func replan(_ start: Date) {
        together(nil) {
            plan?.start = start
            guard Day(start, calendar) != day else { return }
            if came == nil { came = day }
            day = Day(start, calendar); target = Target(day: day, hour: start.hour, animated: false)
        }
    }
    @discardableResult func done(_ task: TaskEntry) -> Bool { leave(task); return change("Hecha") { $0.complete(task.id, true) } }
    /// From its circle in a list: kept at once, whatever happens to the app next. What waits is only the drawing.
    func finish(_ task: TaskEntry) {
        guard !leaving.contains(task.id) else { return }
        Haptic.complete()
        together { leaving.insert(task.id); if !done(task) { leaving.remove(task.id) } }
        Task { try? await Task.sleep(for: .seconds(Self.farewell)); together { leaving.remove(task.id) } }
    }
    func setDue(_ task: TaskEntry, _ due: Day?) {
        change { [today] in $0.setDue(task.id, due, today: today) }; Haptic.pick(light: true)
        if due != nil { askForNotices() }
    }
    // MARK: Where it stands

    func bucket(_ task: TaskEntry) -> TaskBucket { saved.bucket(task, at: now, calendar) }
    /// What is in the block under way is being done: it is not moved until it stops.
    func held(_ task: TaskEntry) -> Bool { saved.running(at: now).map { !$0.isEvent && $0.tasks.contains(task.id) } ?? false }
    func place(_ task: TaskEntry, _ bucket: TaskBucket) {
        if sheet == .later(task.id) { close() }
        guard self.bucket(task) != bucket else { return }
        change(bucket == .someday ? bucket.name : "A " + bucket.name) { $0.place(task.id, bucket) }; Haptic.settle()
    }
    /// «Con fecha»: that day, and not before.
    func postpone(_ task: TaskEntry, to day: Day) {
        if sheet == .later(task.id) { close() }
        change(Spanish.when(day, today: today, calendar).capitalizedFirst) { [today] in $0.setDue(task.id, day, today: today) }
        Haptic.settle(); askForNotices()
    }
    func askLater(_ task: TaskEntry) { Haptic.pick(light: true); sheet = .later(task.id) }
    func remove(_ task: TaskEntry) { leave(task); change("Borrada") { $0.removeTask(task.id) } }
    private func leave(_ task: TaskEntry) { if sheet == .task(task.id) { close() } }
    func rename(_ task: TaskEntry, _ title: String) { if saved.task(task.id).map({ $0.title != title }) ?? false, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { change { $0.rename(task.id, title) } } }
    func setPriority(_ task: TaskEntry, _ priority: Int?) { change { $0.setPriority(task.id, priority) } }
    /// A date still to come, answered from the list: the same as from its notice, which goes too.
    func answer(_ row: AheadRow, _ button: AheadButton) { change(button == .write ? "Apuntado" : "Ya está") { [now, calendar] in $0.answer(row.offer, button, now: now, calendar) }; Haptic.complete() }
    func remove(_ reminder: Reminder) { change(reminder.yearly ? "Quitado" : "Hecho") { $0.removeReminder(reminder.id) }; Haptic.complete() }

    // MARK: A block, new or not

    var planTouched: Bool { plan != nil && (plan != opened || !planText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
    /// On disk as it is written, like what is written in +: iOS may close the app at any moment.
    func keepPlan() {
        if plan != failed { planProblem = nil }
        guard let plan, let opened, planTouched, let data = try? JSONEncoder().encode(PlanDraft(plan: plan, opened: opened, text: planText)) else { return Place.shared?.removeObject(forKey: Self.planKey) ?? () }
        Place.shared?.set(data, forKey: Self.planKey)
    }
    private func dropPlan() { opened = plan; planText = ""; planProblem = nil; Place.shared?.removeObject(forKey: Self.planKey) }
    func discardPlan() { dropPlan(); close() }
    private func show(_ new: BlockPlan) { plan = new; opened = new; planText = ""; planProblem = nil; sheet = .plan }
    /// Another one is asked for with this one half written: first this.
    private func busy() -> Bool {
        guard planTouched else { return false }
        failed = plan; planProblem = "Guarda esto o descártalo antes de abrir otro"; sheet = .plan; Haptic.pick(light: true); return true
    }
    /// What was half written when the app was closed. Its block may have gone meanwhile: then it is a new one.
    func bringPlan() {
        guard let data = Place.shared?.data(forKey: Self.planKey), var draft = try? JSONDecoder().decode(PlanDraft.self, from: data) else { return }
        // Saved, and closed before this could be thrown away.
        if draft.plan.fresh.contains(where: { saved.task($0.id) != nil }) { return Place.shared?.removeObject(forKey: Self.planKey) ?? () }
        if let block = draft.plan.id.flatMap({ saved.block($0) }) {
            let now = saved.plan(for: block); draft.plan = draft.plan.over(now, from: draft.opened); draft.opened = now
        } else { draft.plan.id = nil }
        // Saved already, all of it: there is nothing half written.
        if draft.plan == draft.opened, draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return Place.shared?.removeObject(forKey: Self.planKey) ?? () }
        plan = draft.plan; opened = draft.opened; planText = draft.text; day = Day(draft.plan.start, calendar); sheet = .plan
        // Another day was chosen in it: thrown away, back to where the block is.
        if let block = draft.plan.id.flatMap({ saved.block($0) }), Day(block.start, calendar) != day { came = Day(block.start, calendar) }
    }
    /// Before an action of the sheet: what is written in it goes first. False: it could not be saved, and the sheet says why.
    func planSaved() -> Bool { !planTouched || savePlan() }

    struct Choice: Identifiable, Equatable { var task: TaskEntry, detail: String?; var id: String { task.id } }
    /// What can go in it: what it had, what was just written and the list, with «lo primero» on top.
    var choices: [Choice] {
        guard let plan else { return [] }
        let own = plan.id.flatMap { saved.block($0) }?.tasks.compactMap { saved.task($0) } ?? [], first = saved.first(now: now, calendar)
        let rest = pending.filter { task in !own.contains { $0.id == task.id } && task.id != first?.task.id }
        func plain(_ task: TaskEntry) -> Choice {
            let parts = [task.project, task.due.map { Spanish.due($0, today: today, calendar) } ?? ""].filter { !$0.isEmpty }
            return Choice(task: task, detail: parts.isEmpty ? nil : parts.joined(separator: " · "))
        }
        return plan.fresh.reversed().map(plain) + own.map(plain) + (first.map { f in own.contains { $0.id == f.task.id } ? [] : [Choice(task: f.task, detail: f.why)] } ?? []) + rest.map(plain)
    }
    /// At that hour, with the chosen length (or up to an hour): less if something comes before.
    func openPlan(at start: Date, length: TimeInterval? = nil, tasks: [String] = []) {
        if busy() { return }
        let targetDay = Day(start, calendar)
        let next = saved.blocks(on: targetDay, calendar).map(\.start).filter { $0 > start }.min() ?? targetDay.end(calendar)
        let limit = max(900, next.timeIntervalSince(start))
        let duration = max(900, min(length ?? 3600, limit))
        show(BlockPlan(start: start, length: duration, tasks: tasks))
        Haptic.pick(light: true); scroll(to: start)
    }
    func canAddToRunning(_ task: TaskEntry) -> Bool {
        guard !task.done, let block = saved.running(at: now), !block.isEvent else { return false }
        return !block.tasks.contains(task.id)
    }

    func addToRunning(_ task: TaskEntry) {
        guard !busy(), canAddToRunning(task), let block = saved.running(at: now) else { return }
        show(saved.plan(for: block))
        pick(task.id); keepPlan()
    }

    /// In the first gap from the day on screen, opening the multi-task sheet with `task` checked.
    func openPlan(for task: TaskEntry) {
        let startDay = max(day, today)
        for offset in 0..<14 {
            let candidate = startDay.adding(offset, calendar)
            if let gap = gaps(candidate).first {
                day = candidate
                return openPlan(at: gap.start, tasks: [task.id])
            }
        }
        say("No hay hueco en dos semanas.", undo: nil)
    }
    /// «Hoy a las 15:00».
    private func when(_ block: Block) -> String {
        let text = Spanish.when(Day(block.start, calendar), today: today, calendar); return text.capitalizedFirst + " a las \(block.start.clock)"
    }
    func edit(_ block: Block) { if busy() { return }; show(saved.plan(for: block)); if block.work == nil { scroll(to: block.start) } }
    func pick(_ id: String) {
        Haptic.pick(light: true)
        withAnimation(Move.quick) { if let i = plan?.tasks.firstIndex(of: id) { plan?.tasks.remove(at: i) } else { plan?.tasks.append(id) } }
    }
    func add(_ title: String) {
        let task = TaskEntry(title: title)
        withAnimation(Move.smooth) { plan?.fresh.append(task); plan?.tasks.append(task.id) }
    }
    /// The sheet goes only once it is saved.
    @discardableResult func savePlan(starting: Bool = false) -> Bool {
        // Once: the sheet is still there while it goes down.
        guard sheet == .plan, let plan else { return false }
        let opened = opened ?? plan
        var made: (id: String, others: Int)?, pushed: String?
        let old = plan.id.flatMap { saved.block($0) }?.start
        func said() -> String {
            guard let made, let block = saved.block(made.id) else { return "" }
            return pushed ?? "\(when(block)), \(block.title)"
        }
        let kept = change(made == nil ? nil : said(), animation: Move.entry, failed: "No se ha podido guardar. Lo que has escrito sigue en la ficha") {
            let before = $0; var mine = plan
            if let block = plan.id.flatMap({ before.block($0) }) { mine = plan.over(before.plan(for: block), from: opened) } else { mine.id = nil }
            made = $0.save(mine, starting: starting, now: now, calendar); pushed = made.flatMap { [after = $0] made in after.taken(made.id, since: before, now: now, calendar) ?? after.pushed(since: before, by: made.id, calendar) } }
        guard kept, let made else {
            keepPlan(); failed = self.plan; planProblem = kept ? "Ahí no cabe: cambia la hora o la duración" : "No se ha podido guardar"
            return false
        }
        dropPlan(); close()
        Haptic.settle()
        if starting, let id = plan.id { start(id); return true }
        if saved.block(made.id)?.start != old { askForNotices(for: made.id) }
        return true
    }
    /// «Lo hice» is of the hour it had: one half changed in the sheet is not saved with it.
    func planAtItsHour() { if let opened { plan?.start = opened.start; plan?.length = opened.length } }

    // MARK: Capture

    /// Always blank: what was being written before is in its place already.
    func openCapture() { finishCapture(); Sense.ready(saved); sheet = .capture }
    /// A letter more. It is on this phone at once; it goes to the list, and out to the Mac, when the line is finished, the sheet is closed or the app is left: never «Llam».
    func typed(_ finished: Bool) {
        keepDraft()
        if finished { write(finished: false) }
    }
    private func keepDraft() { Place.shelf.keep(session, .typing) }
    @discardableResult private func write(finished: Bool) -> Bool {
        var next = session, before = saved
        // Read first: most of the times nothing is new, and nothing has to be written.
        var copy = saved; next.write(to: &copy, finished: finished, with: Capturing.reader, now: now, calendar)
        guard copy != saved else { session = next; keepDraft(); return true }
        next = session
        guard change(undoable: false, failed: "No se ha podido guardar. Lo que has escrito sigue en +", { before = $0; next.write(to: &$0, finished: finished, with: Capturing.reader, now: now, calendar) }) else { return false }
        if began == nil { began = before }
        // One at a time it is known who moved for whom.
        let new = next.made.filter { !before.ids.contains($0.id) }, step = JottedUndo(new.map(\.id), before: before, after: saved); steps.append(step)
        if new.count == 1 { backs[new[0].id] = step }
        session = next
        for one in new where CaptureLines.whole(one.line) { session.waits(one.id); understand(one.id, one.line) }
        keepDraft(); return true
    }

    // MARK: Said whole

    /// What is being read, since when.
    @Shown private var reading: [String: Date] = [:]
    /// It is in the list as he said it; read, each thing is in its place. Also with the sheet closed meanwhile, or the phone put away.
    private func understand(_ id: String, _ line: String) {
        reading[id] = .now; Sense.keep(id, line)
        let time = Moment()
        Task {
            let sense = await Sense.read(line, saved); var result: Agenda.Sensed?, before = saved
            reading[id] = nil
            if let sense {
                Sense.forget(id)
                change(undoable: false) { before = $0; result = $0.apply(sense, insteadOf: id, line, now: now, calendar) }
            } else { sync() }
            let here = session.made.contains { $0.id == id }
            withAnimation(Move.smooth) { session.understood(id, result) }
            if here { if result != nil { Haptic.settle() } } else if let result {
                for i in recents.indices where recents[i].id == id { recents[i].parts = result.parts; recents[i].plan = result.plan; recents[i].title = result.title; recents[i].place = result.said; recents[i].id = result.parts.first ?? id }
                say(result.said, undo: AgendaUndo(before: before, after: saved)); askForNotices()
            }
            if sheet == .capture { keepDraft() }
            time.over()
        }
    }
    /// Badly understood: it is back as he said it, and nobody reads it again.
    func asSaid(_ one: CaptureSession.Made) {
        let task = TaskEntry(title: one.line)
        guard change(undoable: false, { $0.drop(one); $0.tasks.insert(task, at: 0) }) else { return }
        withAnimation(Move.smooth) { session.asSaid(one, task.id) }; keepDraft(); Haptic.pick(light: true)
    }

    // MARK: Said aloud, in the field

    @Shown private(set) var hearing = false
    @Shown private(set) var levels: [Double] = []
    func speak() {
        guard !hearing else { Dictation.shared.stop(); return }
        let before = session.current.trimmingCharacters(in: .whitespaces)
        hearing = true; levels = []
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task {
            let why = await Dictation.shared.hear { [self] text, level in
                guard hearing, sheet == .capture else { return }
                levels = level
                let said = (before.isEmpty ? "" : before + " ") + text
                if session.current != said { session.current = said; keepDraft() }
            }
            hearing = false; levels = []
            if let why { say(why, undo: nil); return }
            guard sheet == .capture else { return }
            // One thing of several sentences is one; several things, each its line.
            let lines = session.current.components(separatedBy: ". ")
            if !CaptureLines.whole(session.current) { session.current = Spoken.written(session.current) }
            if lines.contains(where: { !$0.isEmpty }), session.finishLine() { typed(true) }
        }
    }
    /// The app goes to the back, or may: whatever is written is finished. The sheet stays, for who only went to look something up.
    func leaving(_ phase: ScenePhase) {
        if phase != .active {
            goodbye?.cancel(); goodbye = nil
            guard sheet == .capture else { return }
            left = left ?? .now; write(finished: true)
            if phase == .inactive, !session.made.isEmpty {
                Place.shelf.says(JottedUndo(session.ids, before: began == nil ? nil : without, after: saved))
                JottedActivity.show(session.ids.compactMap { saved.jotted($0, now: now, calendar) })
            }
            if phase == .background { let time = Moment(); Task { await JottedActivity.leave(after: 60); time.over() } }
        } else if let left {
            // Locking may say «active» for an instant between two «inactive»: the card would go just when it is about to be seen.
            goodbye = Task { try? await Task.sleep(for: .milliseconds(300)); if !Task.isCancelled { await JottedActivity.leave(after: 0) } }
            self.left = nil; if sheet == .capture, left.timeIntervalSinceNow < -60 { close() } }
    }
    /// The app died with something half written: it is put where it goes, and nothing has to be done again.
    private func recover() {
        // Left by the version before this one, which kept it apart until it was saved.
        if session.isEmpty, let old = Place.shared?.string(forKey: "borrador") { Place.shared?.removeObject(forKey: "borrador"); session = CaptureSession(old); finishCapture() }
        // Being said right now, it is not something left behind.
        for place in JottedShelf.Place.allCases {
            guard !Dictation.shared.listening, session.isEmpty, let kept = Place.shelf.take(place) else { continue }
            session = kept; finishCapture()
        }
    }
    func finishCapture() {
        let lost = dropped; dropped = nil
        guard !session.isEmpty else { session = CaptureSession(); began = nil; steps = []; keepDraft(); if let lost { say("Sin apuntar", undo: lost) }; return }
        guard write(finished: true) else { return }
        let made = session.made, said = session.said, before = began == nil ? nil : without
        session = CaptureSession(); began = nil; steps = []; keepDraft()
        guard !made.isEmpty else { return }
        recents = made; forgets?.cancel(); forgets = Task { [weak self] in try? await Task.sleep(for: .seconds(600)); if !Task.isCancelled { self?.recents = [] } }
        if let lost { say("Sin apuntar lo último", undo: lost) } else { say(said, undo: before.map { AgendaUndo(before: $0, after: saved) }) }
        Haptic.settle()
        let blocks = made.filter { $0.parts == nil }.compactMap { saved.block($0.id) }
        // One thing with its hour: there it is. With several, one stays where one was.
        if made.count == 1, let block = blocks.first { together(nil) { day = Day(block.start, calendar); target = Target(day: day, hour: block.start.hour) } }
        if !blocks.isEmpty || made.contains(where: { one in saved.task(one.id)?.due != nil || saved.reminders.contains { $0.id == one.id } }) { askForNotices() }
    }
    /// From the lock screen, to what it said was written down, and to take it back. Still being written, it is in the sheet with its own «Deshacer».
    func showJotted() {
        reload()
        guard sheet != .capture, let kept = Place.shelf.undo else { return }
        let there = kept.made.filter { saved.jotted($0, now: now, calendar) != nil }; var before = saved; kept.apply(to: &before)
        guard !there.isEmpty else { return }
        sheet = nil
        if there.count == 1, let block = saved.block(there[0]) { tab = .day; day = Day(block.start, calendar); target = Target(day: day, hour: block.start.hour) } else { tab = .tasks }
        say(there.count == 1 ? saved.jotted(there[0], now: now, calendar)!.said : "\(there.count) cosas apuntadas", undo: AgendaUndo(before: before, after: saved))
    }
    // MARK: What was not clear

    var unclear: [(unclear: Unclear, task: TaskEntry, question: Question)] { saved.toClear(now: now, calendar, with: Capturing.reader) }
    func clear(_ one: Unclear, as meaning: Meaning?) {
        change(meaning.map { $0.due == nil ? $0.project : "Para " + Spanish.when($0.due!, today: today, calendar) }) { $0.clear(one, as: meaning) }; Haptic.pick(light: true)
        if meaning?.due != nil { askForNotices() }
    }
    func clearLater() { change { $0.clearLater(now) } }
    func takeBack(_ one: CaptureSession.Made) { recents.removeAll { $0.id == one.id }; let back = backs.removeValue(forKey: one.id); change("Quitado") { if let back { back.apply(to: &$0) } else { $0.drop(one.id) } } }
    /// The same while still writing: its line is out of `session` already.
    func undo(_ one: CaptureSession.Made) {
        if let back = backs.removeValue(forKey: one.id) { change(undoable: false) { back.apply(to: &$0) } }
        typed(true); Haptic.pick(light: true)
    }
    /// Out without the line being written. What was finished stays; and the line comes back with «Deshacer», for a finger that slipped.
    func leaveCapture() {
        if session.changing != nil { session.leaveLine(); return close() }
        guard session.current.contains(where: { !$0.isWhitespace }) else { return close() }
        var whole = session, with = saved; whole.write(to: &with, finished: true, with: Capturing.reader, now: now, calendar)
        session.leaveLine(); typed(true)
        dropped = AgendaUndo(before: with, after: saved); close()
    }
    private func askForNotices() { Task { await Notices.shared.needed() } }
    /// A block just put or moved, still to come.
    private func askForNotices(for id: String?) { if let block = id.flatMap({ saved.block($0) }), block.start > now { askForNotices() } }
    /// He has used a block here, perhaps one planned on the Mac: the next ones will have their hour too.
    private func askIfAhead() { if NoticePlan.make(saved, now: now, calendar).contains(where: { $0.block != nil }) { askForNotices() } }
}

import AppKit

/// One pending operation per task, shared by Bloque and Tareas (`ShellNotchView.marks`). A press of a task's circle in
/// either tab marks the task with the state it asked for: both tabs draw that state at once, with the saving cue (a dimmed
/// circle under a thin turning arc, «guardando…»), and ignore further presses of that task. No feed update releases it
/// (composition may show the task done before the answer, or bring it back identical): only the answer (`settle`,
/// `ShellNotchView.settle`) does, or, when no answer ever arrives, `timeout`, which leaves «Sin respuesta» as the row's
/// refusal. An answer before the feed shows it is drawn until the feed agrees; a refusal stays until the task changes in a
/// feed, is pressed again or leaves both lists. An answer `queued` (accepted locally, reaching the origin later) shows the
/// state asked for with «pendiente de sincronizar» on the row's second line until the task changes away from that state in
/// a feed, is pressed again, leaves both lists or a later answer arrives without `queued`.
///
/// Late answers. `settle` carries no press of its own, so each press that runs out of time leaves one answer owed: the
/// answer that press will still get. The next answer for that task pays it, and the rule is: after a timeout, a late
/// answer updates the row only if no new press happened since; when a newer press (started after the timeout) is waiting,
/// that answer belongs to the old press and is ignored, so the newer press stays pending until an answer of its own. An
/// owed answer that has not arrived within `lateWindow` of its timeout is forgotten (composition never sent it), so it
/// never swallows the answers of later presses.
///
/// Confirmations. Once a queued write reaches its origin, composition sends `settle(id, done: <the queued state>,
/// refusal: nil, queued: false)`. With no press waiting, that clears «pendiente de sincronizar» (no announcement) and keeps
/// the state until the lists agree. With a newer press waiting for the other state (the task pressed again after it was
/// queued), it is the old write's confirmation, not the new press's answer: the press stays pending. It never pays an owed
/// answer of «Late answers».
final class NotchTaskMarks {
    /// The refusal left when a press waits longer than `timeout` for its answer.
    static let noAnswer = "Sin respuesta"
    /// How long a press waits for its answer before it is released.
    var timeout: TimeInterval = 30
    /// How long after its timeout an answer is still taken as the expired press's own (see «Late answers»).
    var lateWindow: TimeInterval = 120
    /// The clock the owed answers are aged by (checks move it).
    var now: () -> Date = Date.init
    /// A press ran out of time without an answer: its task id and the state it asked for. Main thread.
    var expired: (String, Bool) -> Void = { _, _ in }
    /// Pressed and not yet answered: task id → the done state asked for.
    private(set) var pending: [String: Bool] = [:]
    /// Answered before the feeds show it: task id → the state the origin has, drawn until they agree. Never holds a press.
    private(set) var settled: [String: Bool] = [:]
    /// The origin refused the last change (or never answered): task id → the reason, drawn on the row's own line.
    private(set) var refusals: [String: String] = [:]
    /// Accepted locally and waiting to reach its origin: task id → the state queued, «pendiente de sincronizar» on its line.
    private(set) var queued: [String: Bool] = [:]
    /// The state each queued write carries until composition confirms it reached the origin (see «Confirmations»): kept when
    /// a new press takes the note away, so that write's confirmation is never taken for the new press's answer.
    private(set) var unconfirmed: [String: Bool] = [:]
    /// Presses that ran out of time and whose answer has not come: task id → when each timed out (oldest first).
    private(set) var owed: [String: [Date]] = [:]
    /// Each task's press count: the generation of its last press (`press` returns it; checks read it).
    private(set) var generations: [String: Int] = [:]
    private var deadlines: [String: DispatchWorkItem] = [:]

    deinit { deadlines.values.forEach { $0.cancel() } }
    /// A task's state as drawn: the press waiting for its answer, else the answer, else the feed's.
    func shown(_ id: String, feed done: Bool) -> Bool { pending[id] ?? settled[id] ?? done }
    /// Where a task's row goes in Tareas: a completion waiting for its answer stays with the open tasks, drawn done with its
    /// saving cue, so it never disappears under a folded «Hechas» before the origin answers; otherwise as drawn.
    func listedDone(_ id: String, feed done: Bool) -> Bool { pending[id] == true ? false : shown(id, feed: done) }
    func isPending(_ id: String) -> Bool { pending[id] != nil }
    func isQueued(_ id: String) -> Bool { queued[id] != nil }
    /// The row has its second line: a refusal (warning) or «pendiente de sincronizar» (muted).
    func hasLine(_ id: String) -> Bool { refusals[id] != nil || queued[id] != nil }
    /// A press asking for `wanted`; false (nothing changes) while the task's last press waits for its answer.
    @discardableResult func press(_ id: String, wanted: Bool) -> Bool {
        guard pending[id] == nil else { return false }
        settled[id] = nil; refusals[id] = nil; queued[id] = nil; pending[id] = wanted
        generations[id, default: 0] += 1
        deadlines[id]?.cancel()
        let deadline = DispatchWorkItem { [weak self] in self?.expire(id) }
        deadlines[id] = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: deadline)
        return true
    }
    /// What `settle` did with an answer.
    enum Outcome: Equatable {
        /// It answered the waiting press (`asked`: the state that press asked for), or, with none waiting, the last one.
        case answered(asked: Bool?)
        /// It was the late answer of a press that timed out, and a newer press is waiting: ignored.
        case stale
        /// It confirmed a queued write (see «Confirmations»): the note went; a waiting press, if any, still waits.
        case confirmed
    }
    /// The answer to the last press of `id`: releases it and keeps `done` until the feeds agree. `feeds` holds the task's
    /// done state in each list that shows it (empty: the task is in neither, so nothing is kept). `queued`: accepted locally,
    /// reaching the origin later (shown as asked with «pendiente de sincronizar»). See «Late answers» for `.stale`.
    @discardableResult func settle(_ id: String, done: Bool, refusal: String?, queued isQueued: Bool = false, feeds: [Bool]) -> Outcome {
        if refusal == nil, !isQueued, unconfirmed[id] == done, pending[id] != done {
            unconfirmed[id] = nil; queued[id] = nil
            if pending[id] == nil { settled[id] = feeds.isEmpty || feeds.allSatisfy { $0 == done } ? nil : done }
            return .confirmed
        }
        let cutoff = now().addingTimeInterval(-lateWindow)
        var late = (owed[id] ?? []).filter { $0 >= cutoff }
        if !late.isEmpty {
            late.removeFirst()
            owed[id] = late.isEmpty ? nil : late
            // A newer press started after the timeout: this answer is the old press's, and must not resolve the new one.
            if pending[id] != nil { return .stale }
        } else { owed[id] = nil }
        deadlines.removeValue(forKey: id)?.cancel()
        let wanted = pending.removeValue(forKey: id)
        guard !feeds.isEmpty else { settled[id] = nil; refusals[id] = nil; queued[id] = nil; unconfirmed[id] = nil; return .answered(asked: wanted) }
        settled[id] = feeds.allSatisfy { $0 == done } ? nil : done
        refusals[id] = refusal
        queued[id] = refusal == nil && isQueued ? done : nil
        // A newer answer supersedes what an earlier queued write carried.
        unconfirmed[id] = queued[id]
        return .answered(asked: wanted)
    }
    /// New lists: an answer goes once no list disagrees with it; a refusal once its task changes state in a list or leaves
    /// both; «pendiente de sincronizar» once its task changes in a list to another state than the one queued, or leaves
    /// both. Pending presses stay whatever the lists say. Each pair is one list's (id, done) before and after.
    func feedsChanged(_ lists: [(old: [ShellNotchTask], new: [ShellNotchTask])]) {
        let current = lists.flatMap(\.new)
        settled = settled.filter { id, done in current.contains { $0.id == id && $0.done != done } }
        func changed(_ id: String, to keep: (Bool) -> Bool) -> Bool {
            lists.contains { list in
                guard let before = list.old.first(where: { $0.id == id }), let after = list.new.first(where: { $0.id == id }) else { return false }
                return before.done != after.done && keep(after.done)
            }
        }
        refusals = refusals.filter { id, _ in current.contains { $0.id == id } && !changed(id) { _ in true } }
        queued = queued.filter { id, done in current.contains { $0.id == id } && !changed(id) { $0 != done } }
        unconfirmed = unconfirmed.filter { id, _ in current.contains { $0.id == id } }
        owed = owed.filter { id, _ in current.contains { $0.id == id } }
    }
    /// A delete started on the task: its last refusal (or queued note) goes with the row.
    func clearRefusal(_ id: String) { refusals[id] = nil; queued[id] = nil; unconfirmed[id] = nil }
    private func expire(_ id: String) {
        deadlines[id] = nil
        guard let wanted = pending.removeValue(forKey: id) else { return }
        settled[id] = nil; refusals[id] = Self.noAnswer
        owed[id, default: []].append(now())
        expired(id, wanted)
    }
}

/// «pendiente de sincronizar» on a row's second line (the refusal's slot): the change is accepted here and reaches its
/// origin later. 12 pt regular, muted white (0.6, not the warning colour), after a small cloud-with-arrow symbol.
enum NotchQueuedLine {
    static let text = "pendiente de sincronizar"
    static func draw(in rect: NSRect) {
        let icon = NSRect(x: rect.minX, y: rect.minY + 2, width: 13, height: 11)
        NSImage(systemSymbolName: "icloud.and.arrow.up", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .regular).applying(.init(paletteColors: [Theme.white.withAlphaComponent(0.6)])))?
            .draw(in: icon, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NotchText.draw(NotchText.fitted(text, width: rect.width - 20, size: NotchRefusalLine.size, weight: .regular),
                       in: NSRect(x: rect.minX + 18, y: rect.minY, width: rect.width - 18, height: rect.height),
                       size: NotchRefusalLine.size, weight: .regular, alpha: 0.6, color: Theme.white)
    }
}

/// A task's refusal on its own line under the row (Bloque under the title, Tareas under the details): the whole width of
/// the row, 12 pt regular in the muted warning colour (`Theme.warnText` at 0.9, about 9:1 on the black notch), «⚠︎ »
/// first; a reason longer than the line ends in «…» (its full text stays in the circle's accessible name).
enum NotchRefusalLine {
    static let height: CGFloat = 18, size: CGFloat = 12
    static func text(_ reason: String, width: CGFloat) -> String { NotchText.fitted("⚠︎ " + reason, width: width - 2, size: size, weight: .regular) }
    static func draw(_ reason: String, in rect: NSRect) {
        NotchText.draw(text(reason, width: rect.width), in: rect, size: size, weight: .regular, alpha: 0.9, color: Theme.warnText)
    }
}

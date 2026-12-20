import AppKit

/// One pending operation per task, shared by Bloque and Tareas (`ShellNotchView.marks`). A press of a task's circle in
/// either tab marks the task with the state it asked for: both tabs draw that state at once and ignore further presses of
/// that task. No feed update releases it (composition may show the task done before the answer, or bring it back
/// identical): only the answer (`settle`, `ShellNotchView.settle`) does, or, when no answer ever arrives, `timeout`, which
/// leaves «Sin respuesta» as the row's refusal. An answer before the feed shows it is drawn until the feed agrees; a
/// refusal stays until the task changes in a feed, is pressed again or leaves both lists.
final class NotchTaskMarks {
    /// The refusal left when a press waits longer than `timeout` for its answer.
    static let noAnswer = "Sin respuesta"
    /// How long a press waits for its answer before it is released.
    var timeout: TimeInterval = 30
    /// A press ran out of time without an answer: its task id and the state it asked for. Main thread.
    var expired: (String, Bool) -> Void = { _, _ in }
    /// Pressed and not yet answered: task id → the done state asked for.
    private(set) var pending: [String: Bool] = [:]
    /// Answered before the feeds show it: task id → the state the origin has, drawn until they agree. Never holds a press.
    private(set) var settled: [String: Bool] = [:]
    /// The origin refused the last change (or never answered): task id → the reason, drawn on the row's own line.
    private(set) var refusals: [String: String] = [:]
    private var deadlines: [String: DispatchWorkItem] = [:]

    deinit { deadlines.values.forEach { $0.cancel() } }
    /// A task's state as drawn: the press waiting for its answer, else the answer, else the feed's.
    func shown(_ id: String, feed done: Bool) -> Bool { pending[id] ?? settled[id] ?? done }
    func isPending(_ id: String) -> Bool { pending[id] != nil }
    /// A press asking for `wanted`; false (nothing changes) while the task's last press waits for its answer.
    @discardableResult func press(_ id: String, wanted: Bool) -> Bool {
        guard pending[id] == nil else { return false }
        settled[id] = nil; refusals[id] = nil; pending[id] = wanted
        deadlines[id]?.cancel()
        let deadline = DispatchWorkItem { [weak self] in self?.expire(id) }
        deadlines[id] = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: deadline)
        return true
    }
    /// The answer to the last press of `id`: releases it and keeps `done` until the feeds agree. `feeds` holds the task's
    /// done state in each list that shows it (empty: the task is in neither, so nothing is kept). Returns the state that
    /// press asked for (nil when none was waiting).
    @discardableResult func settle(_ id: String, done: Bool, refusal: String?, feeds: [Bool]) -> Bool? {
        deadlines.removeValue(forKey: id)?.cancel()
        let wanted = pending.removeValue(forKey: id)
        guard !feeds.isEmpty else { settled[id] = nil; refusals[id] = nil; return wanted }
        settled[id] = feeds.allSatisfy { $0 == done } ? nil : done
        refusals[id] = refusal
        return wanted
    }
    /// New lists: an answer goes once no list disagrees with it; a refusal once its task changes state in a list or leaves
    /// both. Pending presses stay whatever the lists say. Each pair is one list's (id, done) before and after.
    func feedsChanged(_ lists: [(old: [ShellNotchTask], new: [ShellNotchTask])]) {
        let current = lists.flatMap(\.new)
        settled = settled.filter { id, done in current.contains { $0.id == id && $0.done != done } }
        refusals = refusals.filter { id, _ in
            guard current.contains(where: { $0.id == id }) else { return false }
            return !lists.contains { list in
                guard let before = list.old.first(where: { $0.id == id }), let after = list.new.first(where: { $0.id == id }) else { return false }
                return before.done != after.done
            }
        }
    }
    /// A delete started on the task: its last refusal goes with the row.
    func clearRefusal(_ id: String) { refusals[id] = nil }
    private func expire(_ id: String) {
        deadlines[id] = nil
        guard let wanted = pending.removeValue(forKey: id) else { return }
        settled[id] = nil; refusals[id] = Self.noAnswer
        expired(id, wanted)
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

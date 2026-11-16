import AppKit
import PlannerUI
import AssistantDomain

/// The day drifting from its plan, offered without being asked: a block not started 40 min after its time, a session
/// running 15 min past its block onto the next one, or a meeting landing on a block. The bar shows one quiet pill
/// («Vas 45 min tarde · Reajustar»), never during a deep session; «Reajustar» opens «Planificar mi día» with the rest of
/// today already moved (`DayPlan`), and nothing is written until Ángel saves it. Saving or discarding that plan
/// silences the reasons it answered until something new happens.
extension DesktopOrganizer {
    /// The pill for the first reason not answered yet; nil during a deep session (it waits until the session ends).
    var driftNotice: OrganizerNotice? {
        if let active = runtime.sessions.snapshot().active, ["running", "paused"].contains(active.phase), active.kind == "deep" { return nil }
        guard let reason = driftReasons.first(where: { !driftSilenced.contains($0.key) }) else { return nil }
        switch reason.cause {
        case let .late(minutes): return .drift("Vas " + OrganizerText.duration(minutes) + " tarde")
        case let .overrun(minutes): return .drift("La sesión se alarga " + OrganizerText.duration(minutes))
        case let .meeting(title):
            let short = title.count > 22 ? String(title.prefix(21)) + "…" : title
            return .drift("«" + short + "» pisa tu plan")
        }
    }

    /// Today's reasons from the items the render already has (blocks with their sessions, events, routines) and the
    /// open tasks.
    func updateDrift(_ today: [PlannerItem], now: Date) {
        var input = AssistantInput(now: now, timeZone: calendar.timeZone)
        input.tasks = assistantTasks()
        input.blocks = today.filter { $0.kind == .block }.map {
            AssistantBlock(id: $0.id, taskID: $0.taskID, title: $0.title, start: $0.start, end: $0.end, deep: $0.depth == .deep,
                           own: $0.editable, session: $0.session)
        }
        input.events = today.filter { $0.kind == .event }.map { AssistantSlot(id: $0.id, title: $0.title, start: $0.start, end: $0.end) }
        input.routines = today.filter { $0.kind == .routine }.map { AssistantSlot(id: $0.id, title: $0.title, start: $0.start, end: $0.end) }
        driftReasons = DayPlan.drift(AssistantContext(flow: .replan, input: input))
    }

    /// «Reajustar»: «Planificar mi día», remembering which reasons it answers.
    func openDrift() {
        driftOpened = Set(driftReasons.map(\.key))
        openFlow(.replan)
    }

    /// A plan of the day saved or discarded answers today's current reasons (and the ones it was opened for).
    /// Saved from the pill, it also offers «Día reajustado · Deshacer».
    func answerDrift(saved: Bool) {
        let fromPill = !driftOpened.isEmpty
        driftSilenced.formUnion(driftOpened.union(driftReasons.map(\.key)))
        driftOpened = []
        if saved, fromPill { shell?.offerUndo("Día reajustado.") { [weak self] in self?.undoProposal() } }
        renderStatus()
    }
}

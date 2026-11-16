import Foundation
import CalendarDomain
import TasksDomain
import PlannerUI
import RoutinesDomain
import AssistantDomain
import DeepWorkMCP

/// The local MCP channel: `read_day` reads the same planner data the window shows, and proposals land in the AI
/// panel's ProposalList like the local AI's, so nothing an MCP client sends is written without «Guardar».
extension DesktopOrganizer {
    /// Closures for `MCPServer`; they hop to the main actor, where the organizer lives.
    var mcpHandlers: (readDay: @Sendable (MCPDate) async throws -> MCPDay, propose: @Sendable (MCPProposal) async throws -> Void) {
        let organizer = WeakOrganizer(self)
        return ({ date in await organizer.day(date) },
                { proposal in await MainActor.run { organizer.value?.receive(proposal) } })
    }

    func mcpDay(_ date: MCPDate) -> MCPDay {
        var parts = DateComponents(); parts.year = date.year; parts.month = date.month; parts.day = date.day
        guard let start = calendar.date(from: parts) else { return MCPDay() }
        let range = DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start)!)
        let reading = read(range), now = now()
        let key = RoutineDays.key(start, calendar), today = RoutineDays.key(now, calendar)
        let items = OrganizerPlan.items(reading, now: now).filter { $0.end > range.start && $0.start < range.end }
        var day = MCPDay()
        day.tasks = tasks.items.filter { item in
            guard let due = item.due?.date else { return false }
            return due == key || (key == today && due < key && !item.completed)
        }.map { item in
            MCPTask(id: item.id, title: item.title, source: OrganizerText.source(item), project: item.project.isEmpty ? nil : item.project,
                    due: item.due.flatMap { MCPDate($0.date) }, estimateMinutes: item.estimateMinutes, completed: item.completed)
        }
        day.blocks = items.filter { $0.kind == .block }.map { MCPBlock(id: $0.id, title: $0.title, start: $0.start, end: $0.end, taskID: $0.taskID) }
        day.routines = items.filter { $0.kind == .routine }.map { MCPRoutine(id: $0.id, title: $0.title, start: $0.start, end: $0.end) }
        // From the ledger: the planner folds sessions started from a block into that block's item.
        day.sessions = OrganizerPlan.sessions(reading, now: now, blockIDs: [:]).filter { $0.end > range.start && $0.start < range.end }.map {
            MCPSession(id: $0.id, title: $0.taskID.flatMap { tasks.item(id: $0)?.title } ?? $0.title, start: $0.start, end: $0.end, taskID: $0.taskID)
        }
        let blockIDs = Set(day.blocks.map(\.id))
        day.events = reading.events.filter { !blockIDs.contains($0.eventID) && !$0.cancelled && !$0.declined && !$0.isSegment }.compactMap { event in
            guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > range.start, start < range.end else { return nil }
            return MCPEvent(id: event.eventID, title: event.title, start: start, end: end, calendar: event.calendarTitle, allDay: event.allDay)
        }
        return day
    }

    /// An MCP proposal shown in ProposalList. Moves and postponements become «Fecha» changes, new tasks go to their
    /// project's origin (or the default one) and planned blocks become blocks, of a task or with their own title.
    func receive(_ proposal: MCPProposal) {
        var input = assistantInput(usage: usage)
        // Every open task is addressable: the inbox context validates task ids and checks times against free slots.
        input.tasks = input.tasks.filter { !$0.done }.map { var task = $0; task.day = nil; return task }
        let context = AssistantContext(flow: .inbox, input: input)
        let dates = ISO8601DateFormatter(); dates.timeZone = calendar.timeZone
        var items: [[String: Any]] = []
        proposalOrigins = [:]
        func task(_ id: String) -> TaskItem? { tasks.item(id: id) }
        func add(_ kind: String, _ fields: [String: Any], summary: String, destination: String) {
            items.append(fields.merging(["id": "m\(items.count + 1)", "kind": kind, "summary": summary, "destination": destination]) { a, _ in a })
        }
        switch proposal.content {
        case let .tasks(changes):
            for change in changes {
                switch change {
                case let .create(title, due, estimate, project):
                    let destination = destination(project: project) ?? services.createIn
                    destination.map { proposalOrigins["m\(items.count + 1)"] = $0.origin }
                    var fields: [String: Any] = ["title": title]
                    fields["due"] = due?.description; fields["minutes"] = estimate
                    add("createTask", fields, summary: "Crear «\(title)»", destination: destination?.label ?? "Sin origen conectado")
                case let .move(taskID, date, _), let .postpone(taskID, date):
                    let title = task(taskID)?.title ?? taskID
                    add("setDue", ["taskID": taskID, "due": date.description], summary: "«\(title)» para el \(date.description)",
                        destination: task(taskID).map(OrganizerText.source) ?? "Origen")
                }
            }
        case let .plan(date, blocks):
            var parts = DateComponents(); parts.year = date.year; parts.month = date.month; parts.day = date.day
            let day = calendar.date(from: parts) ?? calendar.startOfDay(for: now())
            for block in blocks {
                let start = day.addingTimeInterval(TimeInterval(block.start.minutes * 60)), end = day.addingTimeInterval(TimeInterval(block.end.minutes * 60))
                let times = ["start": dates.string(from: start), "end": dates.string(from: end)]
                if let taskID = block.taskID {
                    add("createBlock", times.merging(["taskID": taskID]) { a, _ in a },
                        summary: "Bloque «\(task(taskID)?.title ?? block.title)» \(block.start)–\(block.end)", destination: "Google Calendar")
                } else {
                    add("createBlock", times.merging(["title": block.title]) { a, _ in a },
                        summary: "Bloque «\(block.title)» \(block.start)–\(block.end)", destination: "Google Calendar")
                }
            }
        }
        cancelAssistant()
        presentItems(items, context: context, input: input, notice: "Propuesta recibida por MCP" + (proposal.summary.map { ": " + $0 } ?? "."))
    }

    /// Items from outside the AI chat (MCP, Gestor's plan) shown in ProposalList through the same checks as an AI proposal.
    func presentItems(_ items: [[String: Any]], context: AssistantContext, input: AssistantInput, notice: String) {
        presentProposal(ProposalParser.parse(Self.itemsJSON(items), context: context).proposal, context: context, input: input, notice: notice)
    }

    /// With no conversation yet the panel starts the free one first, so its opening never clears the list afterwards.
    func presentProposal(_ proposal: Proposal?, context: AssistantContext, input: AssistantInput, notice: String) {
        let places = proposalPlaces(input)
        aiPlaces = places; aiContext = context
        if composer.flow == nil { composer.begin(flow: .chat, context: freshContext(.chat).0, places: places) }
        if !screen.aiOpen { setAIOpen(true) }
        composer.proposals.saving = .editing
        composer.proposals.show(proposal, context: context, places: places)
        render()
        shell?.notify(notice, expiresAfter: 10)
    }

    static func itemsJSON(_ items: [[String: Any]]) -> String {
        (try? JSONSerialization.data(withJSONObject: ["items": items])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}

/// A weak reference the MCP server's queue may hold; it is only dereferenced on the main actor.
private final class WeakOrganizer: @unchecked Sendable {
    weak var value: DesktopOrganizer?
    init(_ value: DesktopOrganizer) { self.value = value }
    /// The day as the window would show it now: a resting organizer (window out of sight) reads its origins first.
    @MainActor func day(_ date: MCPDate) async -> MCPDay {
        await value?.refreshIfResting()
        return value?.mcpDay(date) ?? MCPDay()
    }
}

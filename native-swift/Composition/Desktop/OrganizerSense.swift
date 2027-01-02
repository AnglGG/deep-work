import Foundation
import CalendarDomain
import CaptureDomain
import RoutinesDomain
import SyncDomain
import TasksDomain

/// Something said whole («me voy el 7 a Bilbao y no sé cómo ir…»), read by who understands it and put in its places with one «Deshacer». His words are on disk
/// until then, and whatever fails they are written down as he said them.
extension DesktopOrganizer {
    private var saidURL: URL { services.directory.appendingPathComponent("dicho.json") }
    private var said: [String] {
        get { (try? Data(contentsOf: saidURL)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [] }
        set {
            guard !newValue.isEmpty else { try? FileManager.default.removeItem(at: saidURL); return }
            try? FileManager.default.createDirectory(at: services.directory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(newValue).write(to: saidURL, options: .atomic)
        }
    }
    private func sensePlans() -> [CaptureSense.Plan] {
        plans(now()).compactMap { event in
            guard let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return nil }
            let first = RoutineDays.key(start, calendar), last = RoutineDays.key(calendar.date(byAdding: .day, value: -1, to: end) ?? start, calendar)
            return .init(name: event.title, day: first, until: last > first ? last : nil)
        }
    }
    func connectSense() {
        capture.reads = { [weak self] text in
            guard let self, services.reader != nil, canPlan else { return false }
            return CaptureSense.isWorth(text, plans: plans(now()).map(\.title))
        }
        capture.onSay = { [weak self] in self?.understand($0) }
        // The app was closed before it was read.
        let left = said; said = []
        for text in left { writeWhole(text) }
    }
    /// As he said it, in the list.
    private func writeWhole(_ text: String) {
        guard let destination = services.createIn else { said = said + [text]; return }
        createTask(CaptureTask(title: String(text.prefix(500)), destination: CaptureDestination(id: Self.destinationID(destination.origin), label: destination.label)))
    }

    func understand(_ text: String) {
        said = said + [text]
        shell?.notify("Apuntando «\(text.prefix(40))\(text.count > 40 ? "…" : "")»")
        func whole() { said.removeAll { $0 == text }; writeWhole(text) }
        let known = sensePlans()
        Task {
            guard let body = try? CaptureSense.question(text, now: now(), calendar: calendar, plans: known), let answer = await services.ask(body),
                  let sense = CaptureSense.answer(answer, now: now(), calendar: calendar, plans: known), case let ops = ops(sense), !ops.isEmpty,
                  let sync = try? orders() else { return whole() }
            let id = UUID().uuidString, words = Self.words(sense)
            guard let done = try? await sync.desk.submit(ops, id: id, title: words) else { return whole() }
            switch done.outcome { case .conflict, .refused: return whole(); case .done, nil: break }
            said.removeAll { $0 == text }; render()
            offerUndo(words) { [weak self] in
                guard let self, let back = SyncOrder(device: "", number: 0, at: now(), ops: ops).undoing(at: now()) else { return }
                // Badly understood: it is back as he said it.
                Task { _ = try? await self.orders().desk.submit(back, id: id + "-u", undoes: id, title: words); self.writeWhole(text); self.render() }
            }
        }
    }
    /// «Bilbao, jueves 7: 4 cosas».
    private static func words(_ sense: CaptureSense) -> String {
        let plan = sense.plans.first?.name ?? sense.tasks.lazy.compactMap(\.plan).first ?? sense.events.lazy.compactMap(\.plan).first, rest = sense.events.count + sense.tasks.count
        let things = rest == 1 ? sense.events.first?.title ?? sense.tasks[0].title : "\(rest) cosas"
        guard let plan else { return rest == 1 ? "Apuntado: \(things)" : "\(things) apuntadas" }
        return rest == 0 ? "«\(plan)», en el calendario" : "«\(plan)»: \(things)"
    }
    /// In the order they are done: what has to be done exists before it goes inside something.
    /// `brought`: tasks there are already, that go `into` that plan and out of any other.
    func ops(_ sense: CaptureSense, into: String = "", _ brought: [SyncBlockTask] = []) -> [SyncOp] {
        var ops: [SyncOp] = [], inside: [String: [SyncBlockTask]] = brought.isEmpty ? [:] : [into: brought]
        for task in sense.tasks {
            let id = UUID().uuidString
            ops.append(.createTask(id: id, title: task.title, due: task.day.map { SyncDue(day: $0) }))
            if let plan = task.plan { inside[plan, default: []].append(SyncBlockTask(id: id, title: task.title)) }
        }
        for event in sense.events {
            guard let day = RoutineDays.date(event.day, calendar), case let parts = event.time.split(separator: ":").compactMap({ Int($0) }), parts.count == 2,
                  let start = calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day) else { continue }
            ops.append(.createBlock(id: UUID().uuidString, title: event.title, span: SyncSpan(start: start, end: start.addingTimeInterval(TimeInterval(event.minutes * 60))), tasks: []))
        }
        let there = plans(now())
        func shown(_ event: CalendarEvent) -> SyncReminder { orderedPlan(event) ?? SyncReminder(id: "event:" + event.eventID, title: event.title, due: SyncDue(day: "")) }
        for name in Set(sense.plans.map(\.name) + inside.keys).sorted() {
            let new = sense.plans.first { CaptureSense.same($0.name, name) }, tasks = inside.filter { CaptureSense.same($0.key, name) }.flatMap(\.value)
            if let event = there.first(where: { CaptureSense.same($0.title, name) }) {
                let from = shown(event); var to = from
                if let new { to.due = SyncDue(day: new.day); to.until = new.until }
                to.tasks = (from.tasks ?? []) + tasks
                if to != from { ops.append(.setPlan(from: from, to: to)) }
            } else if let new { ops.append(.setPlan(from: nil, to: SyncReminder(id: "event:" + UUID().uuidString, title: new.name, due: SyncDue(day: new.day), until: new.until, tasks: tasks))) }
        }
        for event in brought.isEmpty ? [] : there where !CaptureSense.same(event.title, into) {
            let from = shown(event); var to = from
            to.tasks = from.tasks?.filter { task in !brought.contains { $0.id == task.id } }
            if to != from { ops.append(.setPlan(from: from, to: to)) }
        }
        return ops
    }
}

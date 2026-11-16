import AppKit
import TasksUI
import PlannerUI

/// Which Deep Work project a T3 thread belongs to, by fixed rules on its T3 project, in order: 1) its normalised name,
/// or what comes before « · », is a Deep Work project; 2) a folder of its workspace is one («t3-workspaces/budgy» →
/// Budgy, «CutMax/Marketing/…» → CutMax); 3) what comes before « · » is another T3 project resolved the same way
/// («Budky · Vídeos» → Budky → Budgy). No match: nil («Sin proyecto»). No AI and nothing for Ángel to fill in.
enum T3ProjectRules {
    static func key(_ text: String) -> String {
        ProjectCatalog.normalized(text.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " "))
    }
    static func resolve(_ title: String, root: String, projects: [String: String], names: [String]) -> String? {
        resolve(title, root: root, projects: projects, byName: Dictionary(names.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first }), depth: 0)
    }
    private static func resolve(_ title: String, root: String, projects: [String: String], byName: [String: String], depth: Int) -> String? {
        let head = title.components(separatedBy: " · ").first?.trimmingCharacters(in: .whitespaces) ?? title
        if let name = byName[key(title)] ?? byName[key(head)] { return name }
        // The deepest folder first: «…/t3-workspaces/budgy/repos/moviles» → budgy.
        for folder in root.split(separator: "/").reversed() { if let name = byName[key(String(folder))] { return name } }
        if head != title, depth < 3, let parent = projects[head] {
            return resolve(head, root: parent, projects: projects, byName: byName, depth: depth + 1)
        }
        return nil
    }
}

/// States and figures derived from T3's turns, visits and Ángel's messages. Pure: the organizer feeds it what it read.
enum OrganizerAgents {
    /// A turn still «running» after this long is an orphan T3 left behind, not an agent at work.
    static let staleRunning: TimeInterval = 12 * 3600
    /// «Terminó, sin abrir» covers the last day: older unseen results are no longer «en marcha».
    static let unopenedWindow: TimeInterval = 24 * 3600

    /// What really ran: each turn with an end, and a running one only while it is the thread's latest and recent
    /// (it ends now).
    static func spans(_ thread: T3AgentThread, now: Date) -> [DateInterval] {
        thread.turns.enumerated().compactMap { index, turn in
            if let end = turn.end { return end > turn.start ? DateInterval(start: turn.start, end: end) : nil }
            guard working(thread, now: now), index == thread.turns.count - 1, now > turn.start else { return nil }
            return DateInterval(start: turn.start, end: now)
        }
    }
    static func working(_ thread: T3AgentThread, now: Date) -> Bool {
        guard let last = thread.turns.last, last.end == nil, last.status == "running" else { return false }
        return now.timeIntervalSince(last.start) < staleRunning
    }

    /// Ángel is away (asleep, out) after this long without writing in any T3 thread.
    static let away: TimeInterval = 3 * 3600

    /// Each stretch of `away` or more between two of Ángel's messages, in any thread.
    static func silences(_ threads: [T3AgentThread]) -> [DateInterval] {
        let all = threads.flatMap(\.mine).sorted()
        return zip(all, all.dropFirst()).compactMap { $1.timeIntervalSince($0) >= away ? DateInterval(start: $0, end: $1) : nil }
    }

    /// From the end of a completed or failed turn to Ángel's next message in the thread, when no other turn started in
    /// between, without the `silences` (an agent that ended at 2:00, answered at 8:30 after a night with no messages,
    /// did not wait for him). A thread he never answered has no wait.
    static func waits(_ thread: T3AgentThread, silences: [DateInterval] = []) -> [DateInterval] {
        thread.turns.flatMap { turn -> [DateInterval] in
            guard ["completed", "failed"].contains(turn.status), let end = turn.end,
                  let reply = thread.mine.first(where: { $0 > end }),
                  !thread.turns.contains(where: { $0.start > end && $0.start < reply }) else { return [] }
            var parts = [DateInterval(start: end, end: reply)]
            for silence in silences {
                parts = parts.flatMap { part -> [DateInterval] in
                    guard silence.start < part.end, silence.end > part.start else { return [part] }
                    return [DateInterval(start: part.start, end: max(part.start, silence.start)),
                            DateInterval(start: min(part.end, silence.end), end: part.end)].filter { $0.duration > 0 }
                }
            }
            return parts
        }
    }

    /// «Agente trabajando» first (a running turn wins), then «Terminó / Falló, sin abrir»: the last turn ended after
    /// Ángel last opened the thread, which is neither settled nor snoozed and he has not written in since. Cancelled and
    /// interrupted turns are his own doing and never count. Only threads Ángel wrote in: one an agent launched for itself
    /// is part of the thread that launched it, which already shows its own state.
    static func state(_ thread: T3AgentThread, now: Date) -> (state: TaskAgentRow.State, since: Date)? {
        guard thread.owned, !thread.archived, let last = thread.turns.last else { return nil }
        if working(thread, now: now) { return (.working, last.start) }
        guard ["completed", "failed"].contains(last.status), let end = last.end, now.timeIntervalSince(end) < unopenedWindow,
              thread.visited.map({ end > $0 }) ?? true, thread.settled == nil, !(thread.snoozed.map { $0 > now } ?? false),
              !thread.mine.contains(where: { $0 > end }) else { return nil }
        return (last.status == "failed" ? .failed : .finished, end)
    }

    /// The last read: T3's stamp before it and the range it covered.
    struct Read: Equatable { var stamp: String; var start: Date; var end: Date }
    /// T3 wrote nothing since the last read and it covered this range: the same turns, visits and messages, so no
    /// sqlite3. States that only age (24 h, 12 h) are worked out from `now` on what was read.
    static func unchanged(_ last: Read?, stamp: String?, start: Date, end: Date) -> Bool {
        guard let last, let stamp else { return false }
        return stamp == last.stamp && start >= last.start && end <= last.end
    }

    static func minutes(_ spans: [DateInterval], in range: DateInterval) -> Int {
        Int((spans.reduce(0) { total, span in total + (span.intersection(with: range)?.duration ?? 0) } / 60).rounded())
    }
}

/// The organizer's last T3 read and what it shows from it: «En marcha», the notch count and the review's agent figures.
extension DesktopOrganizer {
    /// T3 project of each thread resolved to a Deep Work project (nil: «Sin proyecto»).
    func agentProject(_ thread: T3AgentThread) -> String? {
        T3ProjectRules.resolve(thread.project, root: thread.root, projects: agents.projects, names: catalog.settings.list.map(\.name))
    }

    /// Reads T3 off the main thread: the visible range (and its month in Semana) and the last day for the states.
    func readAgents() async {
        guard let read = services.agents else { return }
        let now = now(), range = visibleRange()
        var start = min(range.start, now.addingTimeInterval(-OrganizerAgents.unopenedWindow))
        if mode == .week, let month = calendar.dateInterval(of: .month, for: anchor) { start = min(start, month.start) }
        let end = max(range.end, now.addingTimeInterval(60))
        // Taken before reading: a write during the read changes it, and the next minute reads again.
        let stamp = services.agentsStamp?()
        if OrganizerAgents.unchanged(agentsRead, stamp: stamp, start: start, end: end) { return }
        // A failed read (T3 missing or busy) keeps the last one: the next minute tries again.
        if case let .success(value) = await Task.detached(priority: .utility, operation: { read(start, end) }).value {
            agents = value
            agentsRead = stamp.map { OrganizerAgents.Read(stamp: $0, start: start, end: end) }
        }
    }

    func agentRows(now: Date) -> [TaskAgentRow] {
        let today = visibleRange(mode: .day, anchor: now)
        let projects = ProjectLogos.projects(catalog.settings)
        let rows = agents.threads.compactMap { thread -> TaskAgentRow? in
            guard let (state, since) = OrganizerAgents.state(thread, now: now) else { return nil }
            let name = agentProject(thread)
            return TaskAgentRow(id: thread.id, title: thread.title, state: state, minutes: Int(now.timeIntervalSince(since) / 60),
                agentMinutes: OrganizerAgents.minutes(OrganizerAgents.spans(thread, now: now), in: today),
                project: name.map { name in projects.first { $0.name == name } ?? TaskProject(name: name) })
        }
        // Results not seen yet first (latest first), then agents at work (latest started first).
        return rows.sorted { a, b in
            a.unopened != b.unopened ? a.unopened : a.minutes < b.minutes
        }
    }

    /// The review's «tu tiempo» against «agentes trabajando», the wait and «Varios proyectos», added to `figures`.
    /// A session counts for its task's project unless, during it, Ángel wrote in T3 threads of another project: then it
    /// goes to «Varios proyectos». Agents alone change nothing and a message never becomes minutes.
    func withAgents(_ figures: PlannerReview.Figures, items: [PlannerItem], range: DateInterval, now: Date, strip: Bool) -> PlannerReview.Figures {
        var f = figures
        let byID = Dictionary(tasks.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let logos = Dictionary(ProjectLogos.projects(catalog.settings).map { ($0.name, $0.logo) }, uniquingKeysWith: { first, _ in first })
        let sessions = items.filter { ($0.kind == .block || $0.kind == .session) && $0.realMinutes > 0 && $0.start >= range.start && $0.start < range.end }
        // Ángel's own messages, with the project of their thread.
        let messages: [(at: Date, project: String)] = agents.threads.flatMap { thread in
            agentProject(thread).map { project in thread.mine.map { ($0, project) } } ?? []
        }
        var you: [String: Int] = [:], mixed = 0, spansOfYou: [String: [DateInterval]] = [:]
        for item in sessions {
            let interval = item.kind == .block ? (item.session ?? DateInterval(start: item.start, end: item.end)) : DateInterval(start: item.start, end: max(item.start, item.end))
            let own = item.taskID.flatMap { byID[$0] }.flatMap(catalog.project)
            let name = own ?? item.project ?? item.title
            let written = Set(messages.filter { interval.contains($0.at) }.map(\.project))
            if written.union(own.map { [$0] } ?? []).count >= 2 { mixed += item.realMinutes; continue }
            you[name, default: 0] += item.realMinutes
            spansOfYou[name, default: []].append(interval)
        }
        var agentMinutes: [String: Int] = [:], agentSpans: [String: [DateInterval]] = [:], waits: [DateInterval] = []
        let silences = OrganizerAgents.silences(agents.threads)
        for thread in agents.threads {
            let spans = OrganizerAgents.spans(thread, now: now)
            let minutes = OrganizerAgents.minutes(spans, in: range)
            waits += OrganizerAgents.waits(thread, silences: silences).compactMap { $0.intersection(with: range) }
            guard minutes > 0 else { continue }
            let name = agentProject(thread) ?? "Sin proyecto"
            agentMinutes[name, default: 0] += minutes
            agentSpans[name, default: []] += spans
        }
        let sources = Dictionary(f.projects.map { ($0.name, $0.source) }, uniquingKeysWith: { first, _ in first })
        let names = Set(you.keys).union(agentMinutes.keys)
        f.projects = names.map { PlannerReview.Project(name: $0, source: sources[$0] ?? nil, minutes: you[$0] ?? 0,
                                                       agentMinutes: agentMinutes[$0] ?? 0, logo: logos[$0] ?? nil) }
            .sorted { ($0.minutes + $0.agentMinutes, $1.name) > ($1.minutes + $1.agentMinutes, $0.name) }.prefix(6).map { $0 }
        if mixed > 0 { f.projects.append(PlannerReview.Project(name: "Varios proyectos", minutes: mixed, mixed: true)) }
        f.you = sessions.reduce(0) { $0 + $1.realMinutes }
        f.agents = agentMinutes.values.reduce(0, +)
        f.waited = Int((waits.reduce(0) { $0 + $1.duration } / 60).rounded())
        f.waitNote = waitNote(waits, total: f.waited)
        if strip { (f.strip, f.days) = weekStrip(range, you: spansOfYou, agents: agentSpans, order: f.projects.filter { !$0.mixed }.map(\.name), logos: logos) }
        return f
    }

    /// «Sobre todo el miércoles.» when one day holds at least half of the wait.
    func waitNote(_ waits: [DateInterval], total: Int) -> String? {
        guard total > 0 else { return nil }
        let byDay = Dictionary(grouping: waits, by: { calendar.startOfDay(for: $0.start) }).mapValues { $0.reduce(0) { $0 + $1.duration } / 60 }
        guard let (day, minutes) = byDay.max(by: { $0.value < $1.value }), byDay.count > 1, minutes * 2 >= Double(total) else { return nil }
        let format = DateFormatter(); format.locale = Locale(identifier: "es_ES"); format.calendar = calendar; format.timeZone = calendar.timeZone
        format.dateFormat = "EEEE"
        return "Sobre todo el " + format.string(from: day) + "."
    }

    /// Per project and day of the week, Ángel's sessions and the agents' turns between 7:00 and 24:00.
    func weekStrip(_ range: DateInterval, you: [String: [DateInterval]], agents: [String: [DateInterval]], order: [String],
                   logos: [String: NSImage?]) -> ([PlannerReview.Strip], [String]) {
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: range.start) }.filter { $0 < range.end }
        let letters = days.map { day -> String in
            ["D", "L", "M", "X", "J", "V", "S"][calendar.component(.weekday, from: day) - 1]
        }
        func fractions(_ spans: [DateInterval], _ day: Date) -> [ClosedRange<Double>] {
            guard let open = calendar.date(byAdding: .hour, value: 7, to: day), let close = calendar.date(byAdding: .day, value: 1, to: day) else { return [] }
            let window = DateInterval(start: open, end: close)
            return spans.compactMap { $0.intersection(with: window) }.filter { $0.duration > 0 }.map { span in
                (span.start.timeIntervalSince(open) / window.duration)...(span.end.timeIntervalSince(open) / window.duration)
            }
        }
        let rows = order.prefix(5).map { name in
            PlannerReview.Strip(name: name, logo: logos[name] ?? nil, you: days.map { fractions(you[name] ?? [], $0) },
                                agents: days.map { fractions(agents[name] ?? [], $0) })
        }
        return (rows, letters)
    }

    /// «Abrir en T3»: T3's own link to the thread (`t3code://threads/<entorno>/<hilo>`).
    func openAgent(_ id: String) {
        guard let url = services.agentLink(id) else { shell?.notify("No se pudo abrir el hilo en T3."); return }
        openURL(url)
    }
}

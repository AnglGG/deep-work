import AppKit
import PlannerUI

/// The week review's own time: «tu tiempo», the time per project (with its logo) and «La semana».
extension DesktopOrganizer {
    /// Every session of `range` counts for its task's project (or its own project, or its title), added to `figures`.
    func withOwnTime(_ figures: PlannerReview.Figures, items: [PlannerItem], range: DateInterval, strip: Bool) -> PlannerReview.Figures {
        var f = figures
        let byID = Dictionary(tasks.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let logos = Dictionary(ProjectLogos.projects(catalog.settings).map { ($0.name, $0.logo) }, uniquingKeysWith: { first, _ in first })
        let sessions = items.filter { ($0.kind == .block || $0.kind == .session) && $0.realMinutes > 0 && $0.start >= range.start && $0.start < range.end }
        var you: [String: Int] = [:], spans: [String: [DateInterval]] = [:]
        for item in sessions {
            let interval = item.kind == .block ? (item.session ?? DateInterval(start: item.start, end: item.end)) : DateInterval(start: item.start, end: max(item.start, item.end))
            let name = item.taskID.flatMap { byID[$0] }.flatMap(catalog.project) ?? item.project ?? item.title
            you[name, default: 0] += item.realMinutes
            spans[name, default: []].append(interval)
        }
        let sources = Dictionary(f.projects.map { ($0.name, $0.source) }, uniquingKeysWith: { first, _ in first })
        f.projects = you.map { PlannerReview.Project(name: $0.key, source: sources[$0.key] ?? nil, minutes: $0.value, logo: logos[$0.key] ?? nil) }
            .sorted { ($0.minutes, $1.name) > ($1.minutes, $0.name) }.prefix(6).map { $0 }
        f.you = sessions.reduce(0) { $0 + $1.realMinutes }
        if strip { (f.strip, f.days) = weekStrip(range, you: spans, order: f.projects.map(\.name), logos: logos) }
        return f
    }

    /// Per project and day of the week, Ángel's sessions between 7:00 and 24:00.
    func weekStrip(_ range: DateInterval, you: [String: [DateInterval]], order: [String], logos: [String: NSImage?]) -> ([PlannerReview.Strip], [String]) {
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
            PlannerReview.Strip(name: name, logo: logos[name] ?? nil, you: days.map { fractions(you[name] ?? [], $0) })
        }
        return (rows, letters)
    }
}

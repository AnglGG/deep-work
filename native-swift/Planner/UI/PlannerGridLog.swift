import AppKit

/// Noting past time from the planner: a stretch of the activity strip or a free slot becomes work done (a registered
/// session) or time lost on an app (a coloured event). The grid only asks; the caller writes (`onLog`).
extension PlannerGrid {
    /// The activity stretch under `point`, if the strip is shown there.
    func activity(at point: NSPoint) -> PlannerActivity? {
        geometry.activityRects(state.activity).last { $0.rect.contains(point) }?.activity
    }
    /// What a free slot notes: the activity stretch at `time` when there is one, else the half hour from the slot; never
    /// past now. Nil for the future.
    func logRange(at time: Date) -> DateInterval? {
        let now = state.now
        if let entry = state.activity.first(where: { $0.start <= time && time < $0.end }), entry.start < now {
            return DateInterval(start: entry.start, end: min(entry.end, now))
        }
        let step = TimeInterval(PlannerGeometry.snapMinutes * 60)
        let start = Date(timeIntervalSince1970: (time.timeIntervalSince1970 / step).rounded(.down) * step)
        let end = min(start.addingTimeInterval(1800), now)
        return end > start ? DateInterval(start: start, end: end) : nil
    }
    /// The distraction app used around `time`, to prefill «Apuntar pérdida de tiempo…».
    func lostApp(at time: Date) -> String? {
        let lost = state.activity.first { $0.start <= time && time < $0.end }?.apps.filter(\.distraction) ?? []
        return (lost.first { $0.spans.contains { $0.start <= time && time < $0.end } } ?? lost.first)?.name
    }
    /// The run of `spans` around `time`: pieces joined when less than 5 min apart, the run holding `time` or else the
    /// nearest one. Nil without spans.
    static func lostRun(_ spans: [DateInterval], near time: Date) -> DateInterval? {
        var runs: [DateInterval] = []
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let last = runs.last, span.start.timeIntervalSince(last.end) < 300 {
                runs[runs.count - 1] = DateInterval(start: last.start, end: max(last.end, span.end))
            } else { runs.append(span) }
        }
        func distance(_ run: DateInterval) -> TimeInterval {
            time < run.start ? run.start.timeIntervalSince(time) : time > run.end ? time.timeIntervalSince(run.end) : 0
        }
        return runs.min { distance($0) < distance($1) }
    }
    /// «Apuntar trabajo…» over the stretch, and «Pérdida de tiempo · App (hh:mm – hh:mm)» for each distraction app (its
    /// own run around the click) or, without distraction, for its main app over the whole stretch.
    func activityMenu(_ entry: PlannerActivity, at time: Date) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        let end = min(entry.end, state.now), calendar = state.calendar
        func hours(_ range: DateInterval) -> String { PlannerText.clock(range.start, calendar) + " – " + PlannerText.clock(range.end, calendar) }
        guard end > entry.start else { return menu }
        let whole = DateInterval(start: entry.start, end: end)
        menu.addItem(PlannerMenuItem("Apuntar trabajo… (" + hours(whole) + ")", key: "", modifiers: []) { [weak self] in
            self?.beginDraft(whole.start, whole.end, log: .work)
        })
        let lost = entry.apps.filter(\.distraction)
        for app in lost.isEmpty ? Array(entry.apps.prefix(1)) : lost {
            // Each app its own hours; an app given without them falls back on the stretch's distraction.
            let run = lost.isEmpty ? nil : Self.lostRun(app.spans.isEmpty ? entry.distraction : app.spans, near: time)
                .map { DateInterval(start: max($0.start, entry.start), end: min($0.end, end)) }
            let range = run.flatMap { $0.duration > 0 ? $0 : nil } ?? whole
            menu.addItem(PlannerMenuItem("Pérdida de tiempo · " + app.name + " (" + hours(range) + ")", key: "", modifiers: []) { [weak self] in
                self?.onLog(range.start, range.end, app.name, .waste)
            })
        }
        return menu
    }
}

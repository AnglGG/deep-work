import AppKit

/// Noting past time from the planner: a stretch of the activity strip or a free slot becomes work done (a registered
/// session) or time lost on an app (a coloured event). The grid only asks; the caller writes (`onLog`).
extension PlannerGrid {
    /// The activity stretch under `point`, in the lane the point is in, if the strip is shown there.
    func activity(at point: NSPoint) -> PlannerActivity? {
        geometry.activityRects(state.activity).last { $0.rect.contains(point) }?.activity
    }
    /// The Mac's stretch at `time`: work is noted from the Mac's lane only.
    func macActivity(at time: Date) -> PlannerActivity? {
        state.activity.first { !$0.iPhone && $0.start <= time && time < $0.end }
    }
    /// What a free slot notes: the Mac's activity stretch at `time` when there is one, else the half hour from the slot;
    /// never past now. Nil for the future.
    func logRange(at time: Date) -> DateInterval? {
        let now = state.now
        if let entry = macActivity(at: time), entry.start < now {
            return DateInterval(start: entry.start, end: min(entry.end, now))
        }
        let step = TimeInterval(PlannerGeometry.snapMinutes * 60)
        let start = Date(timeIntervalSince1970: (time.timeIntervalSince1970 / step).rounded(.down) * step)
        let end = min(start.addingTimeInterval(1800), now)
        return end > start ? DateInterval(start: start, end: end) : nil
    }
    /// The grey of a stretch up to now: what no session (blue) and no distraction (orange) took, a minute or longer.
    func workGaps(_ entry: PlannerActivity) -> [DateInterval] {
        let end = min(entry.end, state.now)
        guard end > entry.start else { return [] }
        let sessions = state.items.compactMap { item -> DateInterval? in
            item.kind == .session ? DateInterval(start: item.start, end: max(item.start, item.end)) : item.session
        }
        // The iPhone's distraction is not work either: saving leaves it out, so the gaps do too.
        let phone = state.activity.filter { $0.iPhone && $0.start < end && $0.end > entry.start }.flatMap(\.distraction)
        let taken = (sessions + entry.distraction + entry.apps.filter(\.distraction).flatMap(\.spans) + phone).sorted { $0.start < $1.start }
        var gaps: [DateInterval] = [], cursor = entry.start
        for span in taken where span.end > cursor && span.start < end {
            if span.start > cursor { gaps.append(DateInterval(start: cursor, end: span.start)) }
            cursor = max(cursor, span.end)
        }
        if cursor < end { gaps.append(DateInterval(start: cursor, end: end)) }
        return gaps.filter { $0.duration >= 60 }
    }
    /// The gap holding `time`, else the nearest one.
    static func gap(_ gaps: [DateInterval], near time: Date) -> DateInterval? {
        func distance(_ gap: DateInterval) -> TimeInterval {
            time < gap.start ? gap.start.timeIntervalSince(time) : time > gap.end ? time.timeIntervalSince(gap.end) : 0
        }
        return gaps.min { distance($0) < distance($1) }
    }
    /// What «Apuntar trabajo aquí…» drafts: the grey gap of the stretch at `time`, or the slot's half hour without one.
    func workRange(at time: Date) -> DateInterval? {
        guard let entry = macActivity(at: time), entry.start < state.now else {
            return logRange(at: time)
        }
        return Self.gap(workGaps(entry), near: time)
    }
    /// The distraction app used around `time` on either device, to prefill «Apuntar pérdida de tiempo…».
    func lostApp(at time: Date) -> String? {
        let lost = state.activity.filter { $0.start <= time && time < $0.end }.flatMap { $0.apps.filter(\.distraction) }
        return (lost.first { $0.spans.contains { $0.start <= time && time < $0.end } } ?? lost.first)?.name
    }
    /// The run of `spans` around `time`: pieces joined when less than 5 min apart, the run holding `time` or else the
    /// nearest one. Nil without spans.
    static func lostRun(_ spans: [DateInterval], near time: Date, join: TimeInterval = 300) -> DateInterval? {
        var runs: [DateInterval] = []
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let last = runs.last, span.start.timeIntervalSince(last.end) < join {
                runs[runs.count - 1] = DateInterval(start: last.start, end: max(last.end, span.end))
            } else { runs.append(span) }
        }
        func distance(_ run: DateInterval) -> TimeInterval {
            time < run.start ? run.start.timeIntervalSince(time) : time > run.end ? time.timeIntervalSince(run.end) : 0
        }
        return runs.min { distance($0) < distance($1) }
    }
    /// A Mac stretch: «Apuntar trabajo…» over the grey gap at the click (and over every gap when there are several).
    /// Both lanes: «Pérdida de tiempo · App (hh:mm – hh:mm)» for each distraction app (its own run around the click) or,
    /// without distraction, for its main app over the whole stretch. An iPhone stretch first says what it was
    /// («iPhone · 17:40 – 17:52 · 12 min» and its apps) and never offers work: the draft it opens is confirmed by Ángel.
    func activityMenu(_ entry: PlannerActivity, at time: Date) -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        let end = min(entry.end, state.now), calendar = state.calendar
        func hours(_ range: DateInterval) -> String { PlannerText.clock(range.start, calendar) + " – " + PlannerText.clock(range.end, calendar) }
        guard end > entry.start else { return menu }
        let whole = DateInterval(start: entry.start, end: end)
        if entry.iPhone {
            for line in PlannerText.activity(entry, calendar).split(separator: "\n") {
                let item = NSMenuItem(title: String(line), action: nil, keyEquivalent: ""); item.isEnabled = false; menu.addItem(item)
            }
            menu.addItem(.separator())
        }
        let gaps = entry.iPhone ? [] : workGaps(entry)
        if let gap = Self.gap(gaps, near: time) {
            menu.addItem(PlannerMenuItem("Apuntar trabajo… (" + hours(gap) + ")", key: "", modifiers: []) { [weak self] in
                self?.beginDraft(gap.start, gap.end, log: .work)
            })
        }
        if gaps.count > 1 {
            // The draft spans the stretch; the caller writes only its gaps.
            let minutes = PlannerText.duration(Int((gaps.reduce(0) { $0 + $1.duration } / 60).rounded()))
            menu.addItem(PlannerMenuItem("Apuntar trabajo en los \(gaps.count) huecos… (" + minutes + ")", key: "", modifiers: []) { [weak self] in
                self?.beginDraft(whole.start, whole.end, log: .work)
            })
        }
        let lost = entry.apps.filter(\.distraction)
        for app in lost.isEmpty ? Array(entry.apps.prefix(1)) : lost {
            // Each app its own hours; an app given without them falls back on the stretch's distraction. On the iPhone
            // only its own use nearest the click, never the pauses joined for drawing.
            let run = entry.iPhone ? Self.lostRun(app.spans, near: time, join: 0)
                : lost.isEmpty ? nil : Self.lostRun(app.spans.isEmpty ? entry.distraction : app.spans, near: time)
            let clipped = run.map { DateInterval(start: max($0.start, entry.start), end: min($0.end, end)) }
            let range = clipped.flatMap { $0.duration > 0 ? $0 : nil } ?? whole
            menu.addItem(PlannerMenuItem("Pérdida de tiempo · " + app.name + " (" + hours(range) + ")", key: "", modifiers: []) { [weak self] in
                self?.onLog(range.start, range.end, app.name, .waste)
            })
        }
        return menu
    }
}

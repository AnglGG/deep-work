import Foundation

/// «Planificar mi día» computed on the Mac, with no AI turn: the rest of today laid out at once from the same context the
/// AI would receive, and checked by the same rules as an AI proposal (`ProposalParser.validate`). Claude only comes in
/// when Ángel asks for a change.
public enum DayPlan {
    /// The planned day's working hours, as the load bar counts them.
    static let dayStartHour = 8, dayEndHour = 20
    /// Without an estimate a task takes this long.
    static let defaultMinutes = 30
    /// A task this long is deep work: it goes to the hours where Ángel works best.
    static let deepMinutes = 60
    /// After a block longer than `longBlock` minutes comes a `rest`-minute break.
    static let longBlock = 90, rest = 10
    /// Gaps shorter than this are left alone.
    static let shortestGap = 15

    /// A one-tap change to the plan, answered here as well. Its text is what the chip says and sends.
    public enum Adjustment: String, CaseIterable, Sendable {
        /// Starts an hour later (each time it is asked).
        case later = "Empezar una hora más tarde"
        /// Only what is overdue, due today or has a time today.
        case urgent = "Solo lo urgente"
        /// A break after every block of `shortRest` minutes or more.
        case rests = "Más descansos"
    }
    /// With «Más descansos» a block this long already gets its break.
    static let shortRest = 45

    /// The adjustments asked so far when the conversation is only the opening message and adjustment chips; nil once
    /// Ángel has written anything else (that goes to Claude).
    public static func adjustments(_ messages: [AssistantMessage]) -> [Adjustment]? {
        let asked = messages.dropFirst().filter { $0.role == .user }.map { Adjustment(rawValue: $0.text) }
        return asked.contains(nil) ? nil : asked.compactMap { $0 }
    }

    /// The reply for the `replan` flow's first turn, or after adjustment chips; nil for any other context.
    public static func reply(_ context: AssistantContext, adjustments: [Adjustment] = []) -> AssistantReply? {
        guard context.flow == .replan, let day = context.coverage.first else { return nil }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = context.timeZone
        let dates = ISO8601DateFormatter(); dates.timeZone = context.timeZone
        func parse(_ text: String) -> Date? { dates.date(from: text) }

        let busy = (context.fixedSlots.map { ($0.start, $0.end) } + (context.blocks ?? []).map { ($0.start, $0.end) })
            .compactMap { pair -> DateInterval? in
                guard let start = parse(pair.0), let end = parse(pair.1), end > start else { return nil }
                return DateInterval(start: start, end: end)
            }
        // A task with a block still to come is planned already; one whose blocks are over is placed again.
        let planned = Set((context.blocks ?? []).filter { parse($0.end).map { $0 > context.now } ?? false }.compactMap(\.taskID))
        let pending = (context.tasks ?? []).enumerated().filter { !planned.contains($0.element.id) }
            .sorted { a, b in
                let (x, y) = (a.element, b.element)
                if x.overdue != y.overdue { return x.overdue }
                let today = context.day ?? ""
                if (x.due == today) != (y.due == today) { return x.due == today }
                return a.offset < b.offset
            }.map(\.element).filter { task in
                !adjustments.contains(.urgent) || task.overdue || task.due == context.day || (task.day == context.day && task.time != nil)
            }
        guard !pending.isEmpty else {
            return AssistantReply(text: adjustments.contains(.urgent) ? "**No tienes nada atrasado ni que venza hoy.**"
                                                                      : "**No te quedan tareas por colocar hoy.**", proposal: nil)
        }

        let open = calendar.date(bySettingHour: dayStartHour, minute: 0, second: 0, of: day.start) ?? day.start
        let close = calendar.date(bySettingHour: dayEndHour, minute: 0, second: 0, of: day.start) ?? day.end
        let delay = TimeInterval(adjustments.filter { $0 == .later }.count * 3600)
        let from = max(open, roundUp(context.now, calendar: calendar)).addingTimeInterval(delay)
        let longBlock = adjustments.contains(.rests) ? shortRest - 1 : Self.longBlock
        let freeNow = from < close ? free(DateInterval(start: from, end: close), minus: busy) : []
        let anyGap = !freeNow.isEmpty
        // With enough sessions, deep work only scores inside his real focus hours.
        let focus = context.focusHours
        let score = Dictionary(context.deepRealByHour?.map { ($0.hour, $0.minutes) } ?? [], uniquingKeysWith: +)
            .filter { focus?.contains(hour: $0.key) ?? true }
        // A project whose tasks run over (or under) gets its estimates stretched by how much, to 5 minutes.
        let drift = Dictionary((context.estimateDrift ?? []).filter(\.matters).map { ($0.project, $0) }, uniquingKeysWith: { first, _ in first })
        let minutes = { (task: AssistantContext.PlannedTask) -> Int in
            let base = task.estimateMinutes ?? defaultMinutes
            guard let ratio = drift[EstimateDrift.project(task.project)]?.ratio else { return base }
            return max(5, Int((Double(base) * ratio / 5).rounded()) * 5)
        }
        typealias Layout = (placed: [(task: AssistantContext.PlannedTask, slot: DateInterval)], left: [AssistantContext.PlannedTask],
                            bestHours: Bool, rests: [String])
        // A task due today at a time of day still to come goes at that time, before anything else is placed; when that
        // time is taken it stays out and the plan says so. A time already gone no longer binds it.
        func appointment(_ task: AssistantContext.PlannedTask) -> Date? {
            guard task.day == context.day, let parts = task.time?.split(separator: ":").compactMap({ Int($0) }), parts.count == 2,
                  let start = calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day.start), start >= context.now else { return nil }
            return start
        }
        var timed: [(task: AssistantContext.PlannedTask, slot: DateInterval)] = [], clashing: [AssistantContext.PlannedTask] = []
        for task in pending {
            guard let start = appointment(task) else { continue }
            let slot = DateInterval(start: start, duration: TimeInterval(minutes(task) * 60))
            let taken = busy + timed.map(\.slot)
            if slot.end <= day.end, !taken.contains(where: { $0.start < slot.end && $0.end > slot.start }) { timed.append((task, slot)) }
            else { clashing.append(task) }
        }
        let fixed = Set((timed.map(\.task) + clashing).map(\.id)), flexible = pending.filter { !fixed.contains($0.id) }
        // A long one keeps its break after it, like the blocks placed below.
        // Times set in the origin win: when another timed task or an event starts inside that break, the plan says so.
        func breakAfter(_ slot: DateInterval) -> DateInterval { DateInterval(start: slot.end, duration: TimeInterval(rest * 60)) }
        let wantRest = timed.filter { minutes($0.task) > longBlock }
        let timedRests = wantRest.filter { entry in
            !(busy + timed.map(\.slot)).contains { $0.start < breakAfter(entry.slot).end && $0.end > entry.slot.end }
        }
        let noRest = wantRest.filter { entry in !timedRests.contains { $0.task.id == entry.task.id } }.map(\.task.title)
        let rested = Set(timedRests.map(\.task.id))
        let initial = freeNow.flatMap { free($0, minus: timed.map { entry in
            rested.contains(entry.task.id) ? DateInterval(start: entry.slot.start, end: breakAfter(entry.slot).end) : entry.slot
        }) }
        /// First fit in `order`; deep work goes to the hours where Ángel works best.
        func place(_ order: [AssistantContext.PlannedTask]) -> Layout {
            var gaps = initial, layout: Layout = (timed, clashing, false, timedRests.map(\.task.title))
            for task in order {
                let length = TimeInterval(minutes(task) * 60)
                // Where it can start: each gap's start and, for deep work, each full hour inside a gap.
                let isDeep = minutes(task) >= deepMinutes && !score.isEmpty
                // A long block keeps its break free unless the day ends right after it.
                let rest = minutes(task) > longBlock ? TimeInterval(Self.rest * 60) : 0
                func need(_ gap: DateInterval) -> TimeInterval { length + (gap.end < close ? rest : 0) }
                let starts: [(gap: Int, start: Date)] = gaps.indices.flatMap { index -> [(gap: Int, start: Date)] in
                    let gap = gaps[index]
                    guard gap.duration >= need(gap) else { return [] }
                    var options = [gap.start]
                    if isDeep, var hour = calendar.dateInterval(of: .hour, for: gap.start)?.end {
                        while hour.addingTimeInterval(need(gap)) <= gap.end { options.append(hour); hour = hour.addingTimeInterval(3600) }
                    }
                    return options.map { (index, $0) }
                }
                func value(_ start: Date) -> Int {
                    var total = 0, cursor = start
                    while cursor < start.addingTimeInterval(length) {
                        total += score[calendar.component(.hour, from: cursor)] ?? 0
                        cursor = cursor.addingTimeInterval(3600)
                    }
                    return total
                }
                let chosen = isDeep ? starts.max { value($0.start) < value($1.start) || (value($0.start) == value($1.start) && $0.start > $1.start) } : starts.first
                guard let (index, begin) = chosen else { layout.left.append(task); continue }
                if isDeep, let first = starts.first, value(begin) > value(first.start) { layout.bestHours = true }
                let slot = DateInterval(start: begin, duration: length)
                layout.placed.append((task, slot))
                if rest > 0 { layout.rests.append(task.title) }
                let taken = DateInterval(start: slot.start, end: slot.end.addingTimeInterval(rest))
                var remaining = gaps; remaining.remove(at: index)
                gaps = (remaining + free(gaps[index], minus: [taken])).sorted { $0.start < $1.start }
            }
            return layout
        }
        // Deep work first gets it the best hours; short tasks first win when that fits more tasks. The order inside
        // each group stays.
        let deep = flexible.filter { minutes($0) >= deepMinutes }, shallow = flexible.filter { minutes($0) < deepMinutes }
        let deepFirst = place(deep + shallow), shallowFirst = place(shallow + deep)
        let layout = shallowFirst.placed.count > deepFirst.placed.count ? shallowFirst : deepFirst
        var placed = layout.placed, left = layout.left
        let bestHours = layout.bestHours, rests = layout.rests
        placed.sort { $0.slot.start < $1.slot.start }

        let time = DateFormatter(); time.locale = Locale(identifier: "es_ES"); time.timeZone = context.timeZone; time.dateFormat = "H:mm"
        let raw: [Any] = placed.enumerated().map { index, entry in
            ["id": "d\(index + 1)", "kind": "createBlock", "taskID": entry.task.id,
             "start": dates.string(from: entry.slot.start), "end": dates.string(from: entry.slot.end),
             "summary": "«\(entry.task.title)» a las \(time.string(from: entry.slot.start))", "destination": "Google Calendar"]
        }
        let proposal = ProposalParser.validate(raw, context: context)
        let accepted = Set(proposal.items.compactMap(\.taskID))
        left += placed.filter { !accepted.contains($0.task.id) }.map(\.task)
        placed.removeAll { !accepted.contains($0.task.id) }

        let quoted = left.prefix(3).map { "«\($0.title)»" }.joined(separator: ", ") + (left.count > 3 ? "…" : "")
        let headline: String
        if placed.isEmpty {
            headline = !anyGap
                ? "**No queda hueco libre hoy para \(pending.count == 1 ? "tu tarea" : "tus \(pending.count) tareas").**"
                : "**Ninguna tarea cabe entera en los huecos que quedan hoy.**"
        } else if left.isEmpty {
            headline = placed.count == 1 ? "**Te cabe la tarea que queda.**" : "**Te caben las \(placed.count) tareas.**"
        } else {
            headline = "**Te caben \(placed.count) de \(pending.count) tareas; " + (left.count == 1 ? "queda fuera " : "quedan fuera ") + quoted + ".**"
        }
        var lines = [headline]
        if bestHours, let first = placed.first(where: { minutes($0.task) >= deepMinutes }) {
            lines.append("- Lo largo va a las \(time.string(from: first.slot.start)), " + (focus.map { "dentro de tu foco real (\($0.text))." } ?? "cuando sueles concentrarte mejor."))
        } else if let focus, !placed.isEmpty {
            lines.append("- Tu foco real: \(focus.text) (\(focus.sessions) sesiones en \(focus.days) días).")
        }
        let stretched = Set(placed.map { EstimateDrift.project($0.task.project) }).compactMap { drift[$0] }.sorted { $0.project < $1.project }
        for entry in stretched.prefix(2) {
            lines.append("- En \(entry.project) sueles tardar \(entry.ratioText) lo previsto: " + (entry.ratio > 1 ? "alargo" : "acorto") + " sus bloques.")
        }
        if delay > 0, !placed.isEmpty { lines.append("- Empiezo a partir de las \(time.string(from: from)).") }
        if adjustments.contains(.urgent) { lines.append("- Solo lo atrasado, lo que vence hoy y lo que tiene hora.") }
        let unrested = noRest.filter { title in placed.contains { $0.task.title == title } }
        for title in unrested { lines.append("- Tras «\(title)» no queda descanso: lo siguiente tiene hora justo después.") }
        if adjustments.contains(.rests), !rests.isEmpty {
            lines.append("- Dejo \(rest) min de descanso tras \(unrested.isEmpty ? "cada bloque" : "los demás bloques") de \(shortRest) min o más.")
        } else if let title = rests.first, placed.contains(where: { $0.task.title == title }) {
            lines.append("- Tras «\(title)» dejo \(rest) min de descanso.")
        }
        for task in clashing {
            lines.append("- «\(task.title)» es a las \(task.time ?? "") y ese rato está ocupado.")
        }
        if let long = left.first(where: { minutes($0) >= deepMinutes && !fixed.contains($0.id) }), !placed.isEmpty {
            let length = minutes(long), hours = length / 60, rest = length % 60
            lines.append("- «\(long.title)» (\(hours) h\(rest > 0 ? " \(rest) min" : "")) no cabe entera hoy; dime si la parto.")
        }
        if !placed.isEmpty { lines.append("Arrastra un bloque del calendario para moverlo, o dime qué cambiar.") }
        return AssistantReply(text: lines.joined(separator: "\n"), proposal: placed.isEmpty ? nil : proposal)
    }

    /// `date` rounded up to the next five minutes.
    static func roundUp(_ date: Date, calendar: Calendar) -> Date {
        let minute = calendar.component(.minute, from: date), second = calendar.component(.second, from: date)
        let extra = (5 - minute % 5) % 5
        let base = date.addingTimeInterval(TimeInterval(-second))
        return base.addingTimeInterval(TimeInterval(extra == 0 && second > 0 ? 5 * 60 : extra * 60))
    }

    /// What is left of `range` once `busy` is taken out, without gaps shorter than `shortestGap`.
    static func free(_ range: DateInterval, minus busy: [DateInterval]) -> [DateInterval] {
        var result = [range]
        for taken in busy {
            result = result.flatMap { part -> [DateInterval] in
                guard taken.start < part.end && taken.end > part.start else { return [part] }
                var pieces: [DateInterval] = []
                if taken.start > part.start { pieces.append(DateInterval(start: part.start, end: taken.start)) }
                if taken.end < part.end { pieces.append(DateInterval(start: taken.end, end: part.end)) }
                return pieces
            }
        }
        return result.filter { $0.duration >= TimeInterval(shortestGap * 60) }
    }
}

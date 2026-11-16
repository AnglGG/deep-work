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

        let open = calendar.date(bySettingHour: dayStartHour, minute: 0, second: 0, of: day.start) ?? day.start
        let close = calendar.date(bySettingHour: dayEndHour, minute: 0, second: 0, of: day.start) ?? day.end
        let delay = TimeInterval(adjustments.filter { $0 == .later }.count * 3600)
        let from = max(open, roundUp(context.now, calendar: calendar)).addingTimeInterval(delay)
        // Own blocks left behind (not started 40 min after their time), under a meeting or after a session that ran
        // long move forward first, keeping their order and length; the tasks are placed around them.
        let shift = Self.shift(context, from: from, close: close)
        let movedSlots = Dictionary(shift.moved.map { ($0.block.id, $0.slot) }, uniquingKeysWith: { first, _ in first })
        let finalBlocks = (context.blocks ?? []).compactMap { block -> (block: AssistantContext.Block, slot: DateInterval)? in
            if let slot = movedSlots[block.id] { return (block, slot) }
            guard let start = parse(block.start), let end = parse(block.end), end > start else { return nil }
            return (block, DateInterval(start: start, end: end))
        }
        let busy = context.fixedSlots.compactMap { slot -> DateInterval? in
            guard let start = parse(slot.start), let end = parse(slot.end), end > start else { return nil }
            return DateInterval(start: start, end: end)
        } + finalBlocks.map(\.slot)
        // A task with a block still to come is planned already (where the shift leaves it, or left today when it no
        // longer fits); one whose blocks are over is placed again.
        // A session still running (it reaches now) keeps its task planned too.
        let planned = Set(finalBlocks.filter { $0.slot.end > context.now || (context.sessions[$0.block.id]?.end ?? .distantPast) >= context.now }
            .compactMap(\.block.taskID) + shift.unfit.compactMap(\.taskID))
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
        guard !pending.isEmpty || !shift.moved.isEmpty || !shift.unfit.isEmpty else {
            return AssistantReply(text: adjustments.contains(.urgent) ? "**No tienes nada atrasado ni que venza hoy.**"
                                                                      : "**No te quedan tareas por colocar hoy.**", proposal: nil)
        }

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
        var raw: [[String: Any]] = shift.moved.enumerated().map { index, entry in
            ["id": "m\(index + 1)", "kind": "moveBlock", "blockID": entry.block.id,
             "start": dates.string(from: entry.slot.start), "end": dates.string(from: entry.slot.end),
             "summary": "«\(entry.block.title)» pasa a las \(time.string(from: entry.slot.start))", "destination": "Google Calendar"]
        }
        // What no longer fits today is offered for tomorrow, unticked: the block stays where it is unless he ticks it.
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: day.start).map { day in
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
        let openTasks = Dictionary((context.tasks ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var later: [String] = []
        for (index, block) in shift.unfit.enumerated() {
            guard let taskID = block.taskID, let task = openTasks[taskID], let tomorrow, !later.contains(taskID) else { continue }
            later.append(taskID)
            raw.append(["id": "t\(index + 1)", "kind": "setDue", "taskID": taskID, "due": tomorrow,
                        "summary": "«\(task.title)» pasa a mañana", "destination": task.source])
        }
        raw += placed.enumerated().map { index, entry in
            ["id": "d\(index + 1)", "kind": "createBlock", "taskID": entry.task.id,
             "start": dates.string(from: entry.slot.start), "end": dates.string(from: entry.slot.end),
             "summary": "«\(entry.task.title)» a las \(time.string(from: entry.slot.start))", "destination": "Google Calendar"]
        }
        // Whatever lands where a moved block was depends on that move (unticking the move blocks it).
        let oldSlots = shift.moved.enumerated().compactMap { index, entry -> (id: String, slot: DateInterval)? in
            guard let start = parse(entry.block.start), let end = parse(entry.block.end), end > start else { return nil }
            return ("m\(index + 1)", DateInterval(start: start, end: end))
        }
        raw = raw.map { item in
            guard let start = (item["start"] as? String).flatMap(parse), let end = (item["end"] as? String).flatMap(parse) else { return item }
            let id = item["id"] as? String
            let needs = oldSlots.filter { $0.id != id && $0.slot.start < end && $0.slot.end > start }.map(\.id)
            var item = item
            if !needs.isEmpty { item["dependsOn"] = needs }
            return item
        }
        var proposal = ProposalParser.validate(raw, context: context)
        proposal.unchecked = Set(proposal.items.filter { $0.kind == .setDue }.map(\.id))
        let accepted = Set(proposal.items.filter { $0.kind == .createBlock }.compactMap(\.taskID))
        left += placed.filter { !accepted.contains($0.task.id) }.map(\.task)
        placed.removeAll { !accepted.contains($0.task.id) }
        let movedIDs = Set(proposal.items.filter { $0.kind == .moveBlock }.compactMap(\.blockID))
        let moved = shift.moved.filter { movedIDs.contains($0.block.id) }
        let offered = Set(proposal.items.filter { $0.kind == .setDue }.compactMap(\.taskID))

        var shiftLines: [String] = []
        if !moved.isEmpty || !shift.unfit.isEmpty {
            shiftLines.append(moved.isEmpty ? "**Tus bloques ya no caben hoy.**"
                              : moved.count == 1 ? "**Reajusto el resto del día: muevo 1 bloque.**"
                              : "**Reajusto el resto del día: muevo \(moved.count) bloques.**")
            if let reason = shift.reasons.first { shiftLines.append("- " + reason.line) }
            for entry in moved.prefix(5) { shiftLines.append("- «\(entry.block.title)» pasa a las \(time.string(from: entry.slot.start)).") }
            if moved.count > 5 { shiftLines.append("- Y \(moved.count - 5) más.") }
            for block in shift.unfit {
                shiftLines.append("- «\(block.title)» ya no cabe hoy" + (block.taskID.map(offered.contains) == true ? "; márcala si la pasas a mañana." : "."))
            }
        }
        guard !pending.isEmpty else {
            shiftLines.append("Arrastra un bloque del calendario para moverlo, o dime qué cambiar.")
            return AssistantReply(text: shiftLines.joined(separator: "\n"), proposal: proposal.items.isEmpty ? nil : proposal)
        }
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
        var lines = shiftLines + [headline]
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
        if !placed.isEmpty || !moved.isEmpty { lines.append("Arrastra un bloque del calendario para moverlo, o dime qué cambiar.") }
        return AssistantReply(text: lines.joined(separator: "\n"), proposal: proposal.items.isEmpty ? nil : proposal)
    }

    /// A block not started this long after its time is left behind: the day is offered again with it moved.
    public static let lateMinutes = 40
    /// A session this long past its block pushes the blocks it overlaps.
    public static let overrunMinutes = 15

    /// Why an own block of today has to move. `key` names this very reason (the block and its time, or the meeting and
    /// its time), so «Ahora no» silences it until something new happens.
    public struct Reason: Equatable, Sendable {
        public enum Cause: Equatable, Sendable {
            /// The block should have started `minutes` ago.
            case late(minutes: Int)
            /// The session of the block before it runs `minutes` past its end.
            case overrun(minutes: Int)
            /// An event (a meeting) now falls on the block.
            case meeting(title: String)
        }
        public let key: String, cause: Cause, block: String
        /// What the plan says about it.
        var line: String {
            switch cause {
            case let .late(minutes): "«\(block)» debía empezar hace \(duration(minutes))."
            case let .overrun(minutes): "La sesión anterior se alarga \(duration(minutes)) y pisa «\(block)»."
            case let .meeting(title): "«\(title)» pisa «\(block)»."
            }
        }
    }

    /// «40 min», «1 h 10 min».
    static func duration(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        return hours == 0 ? "\(rest) min" : rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// The reasons the rest of today needs moving, as of the context's `now` (nil when nothing does, or outside the
    /// working hours): what Deep Work offers on its own, without Ángel asking for a plan.
    public static func drift(_ context: AssistantContext) -> [Reason] {
        guard context.flow == .replan, let day = context.coverage.first else { return [] }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = context.timeZone
        guard let open = calendar.date(bySettingHour: dayStartHour, minute: 0, second: 0, of: day.start),
              let close = calendar.date(bySettingHour: dayEndHour, minute: 0, second: 0, of: day.start),
              context.now >= open, context.now < close else { return [] }
        return shift(context, from: max(open, roundUp(context.now, calendar: calendar)), close: close).reasons
    }

    struct Shift {
        var moved: [(block: AssistantContext.Block, slot: DateInterval)] = []
        /// Displaced blocks with no room left today; they stay where they are.
        var unfit: [AssistantContext.Block] = []
        var reasons: [Reason] = []
    }

    /// Moves forward, in order and keeping their length, the own blocks not started that are left behind
    /// (`lateMinutes`), fall under an event or under a session that ran `overrunMinutes` past its block, and the ones
    /// those moves land on. A block with nowhere to go before `close` stays put, and the rest flow around it.
    static func shift(_ context: AssistantContext, from: Date, close: Date) -> Shift {
        let dates = ISO8601DateFormatter(); dates.timeZone = context.timeZone
        func interval(_ start: String, _ end: String) -> DateInterval? {
            guard let start = dates.date(from: start), let end = dates.date(from: end), end > start else { return nil }
            return DateInterval(start: start, end: end)
        }
        let now = context.now
        let open = Set((context.tasks ?? []).map(\.id))
        let blocks = (context.blocks ?? []).compactMap { block in interval(block.start, block.end).map { (block: block, slot: $0) } }
        // A block with a session, or whose task is already done, stays where it is.
        func movable(_ block: AssistantContext.Block) -> Bool {
            block.own && context.sessions[block.id] == nil && (block.taskID.map(open.contains) ?? true)
        }
        let events = (context.events ?? []).compactMap { event in interval(event.start, event.end).map { (event: event, slot: $0) } }
        var fixed = context.fixedSlots.compactMap { interval($0.start, $0.end) }
        var overruns: [(slot: DateInterval, minutes: Int, block: String)] = []
        for entry in blocks where !movable(entry.block) {
            guard let session = context.sessions[entry.block.id] else { fixed.append(entry.slot); continue }
            fixed.append(DateInterval(start: min(entry.slot.start, session.start), end: max(entry.slot.end, session.end)))
            let over = Int(session.end.timeIntervalSince(entry.slot.end) / 60)
            if over >= overrunMinutes { overruns.append((DateInterval(start: entry.slot.end, end: session.end), over, entry.block.id)) }
        }
        let candidates = blocks.filter { movable($0.block) }.sorted { $0.slot.start < $1.slot.start }

        func pass(_ staying: Set<String>) -> Shift {
            var result = Shift(), busy = fixed + candidates.filter { staying.contains($0.block.id) }.map(\.slot)
            // Moved blocks keep their order: none starts before the previous one moved ends.
            var landed: [DateInterval] = [], cursor = Date.distantPast
            for (block, slot) in candidates where !staying.contains(block.id) {
                var reason: Reason?, earliest = max(from, slot.start)
                if slot.start <= now.addingTimeInterval(TimeInterval(-lateMinutes * 60)) {
                    reason = Reason(key: "late:\(block.id)@\(block.start)", cause: .late(minutes: Int(now.timeIntervalSince(slot.start) / 60)), block: block.title)
                    earliest = from
                } else if slot.end > now, let hit = events.first(where: { $0.slot.end > now && $0.slot.start < slot.end && $0.slot.end > slot.start }) {
                    reason = Reason(key: "event:\(hit.event.id)@\(hit.event.start)", cause: .meeting(title: hit.event.title), block: block.title)
                } else if slot.end > now, let hit = overruns.first(where: { $0.slot.start < slot.end && $0.slot.end > slot.start }) {
                    reason = Reason(key: "overrun:\(hit.block)", cause: .overrun(minutes: hit.minutes), block: block.title)
                } else if !landed.contains(where: { $0.start < slot.end && $0.end > slot.start }) {
                    busy.append(slot); continue
                }
                if let reason, !result.reasons.contains(where: { $0.key == reason.key }) { result.reasons.append(reason) }
                let length = slot.duration
                earliest = max(earliest, cursor)
                let gap = earliest < close ? free(DateInterval(start: earliest, end: close), minus: busy).first { $0.duration >= length } : nil
                guard let gap else { result.unfit.append(block); continue }
                let placed = DateInterval(start: gap.start, duration: length)
                busy.append(placed); landed.append(placed); cursor = placed.end
                result.moved.append((block, placed))
            }
            return result
        }
        // A block that does not fit keeps its slot, and the others are laid out again around it.
        var staying: Set<String> = [], result = pass([])
        while !result.unfit.isEmpty, !Set(result.unfit.map(\.id)).isSubset(of: staying) {
            let unfit = result.unfit
            staying.formUnion(unfit.map(\.id))
            let reasons = result.reasons
            result = pass(staying)
            result.unfit = unfit + result.unfit.filter { block in !unfit.contains { $0.id == block.id } }
            result.reasons = reasons + result.reasons.filter { reason in !reasons.contains { $0.key == reason.key } }
        }
        return result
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

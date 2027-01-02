import CaptureDomain
import Foundation
import SyncAdapter
import SyncDomain
import TasksDomain

/// The phone's end of the synchronisation, and the only file that knows `SyncDomain` and iCloud.
///
/// The agenda file is what everybody here changes (app, widgets, Siri). This compares it with the last agenda it sent, turns the
/// difference into one order, and brings back the Mac's picture. An order is on disk before it leaves, so nothing is lost.
@MainActor public final class Connection {
    /// `again`: it can be asked for again; told too late, what it was is no longer kept.
    public struct Failure: Identifiable, Equatable, Sendable { public var id: String, title: String, reason: String, again = true }

    private let store: AgendaStore, client: SyncClient, sent: SyncStore, going: SyncStore, calendar: Calendar, now: () -> Date
    /// The Mac's picture `last` came from, with what has left since: a photo may be here already that Ángel has not seen, and a change is made over what he saw.
    private var last: Agenda, shown: SyncPicture, cloud: CloudSyncTransport?
    private let real: Bool
    private var behind = false

    /// Over iCloud, when the app is signed for `container`; with nil what changes waits on disk and goes out with the first real one.
    public convenience init(store: AgendaStore, container: String?, folder: URL, calendar: Calendar, now: @escaping () -> Date) throws {
        let cloud = container.map(CloudSyncTransport.init(container:))
        try self.init(store: store, transport: cloud, folder: folder, calendar: calendar, now: now)
        self.cloud = cloud
    }
    /// Asks to be woken when the Mac publishes. Harmless to repeat.
    public func subscribe() async { try? await cloud?.subscribe(as: "iphone") }
    public static func isSync(_ userInfo: [AnyHashable: Any]) -> Bool { CloudSyncTransport.isSync(userInfo) }

    /// Why this may not be what the Mac has, when Ángel can do something about it.
    public var trouble: String? {
        if case let .blocked(reason)? = client.problem { return reason }
        if client.needsUpdate { return "Actualiza Deep Work en el iPhone" }
        if let since = last.recovered, now().timeIntervalSince(since) < 24 * 3600 { return "Se dañó el archivo del iPhone y lo he recuperado: revisa lo último que apuntaste" }
        if real, client.problem == nil, client.photoAt == nil { return "Abre Deep Work en el Mac para ver aquí tu día" }
        return silence
    }
    /// The app is in front of him: that something was recovered is said for one more day.
    public func looked() {
        let now = Date(timeIntervalSince1970: now().timeIntervalSince1970.rounded(.down))
        if let since = last.recovered, since > now { _ = try? store.update { if $0.recovered != nil { $0.recovered = now } } }
    }
    /// A night with the Mac asleep is nothing to say; more than that, and what he does here is not getting there, or the day he sees is an old one.
    private static let patience: TimeInterval = 18 * 3600, quiet: TimeInterval = 36 * 3600
    private var asked: Date?
    private var silence: String? {
        let now = now()
        // Only once it has been asked: when the app opens, what it has is of the last time.
        guard let heard = client.photoAt, let asked, (0..<300).contains(now.timeIntervalSince(asked)) else { return nil }
        let last = Spanish.when(Day(heard, calendar), today: Day(now, calendar), calendar) + " a las \(Spanish.clock(heard, calendar))"
        // Not those the Mac has and says why they wait (Todoist does not answer).
        let lost = client.pending.filter { client.waiting[$0.id] == nil }, waiting = lost.count
        if let first = lost.map(\.at).min(), now.timeIntervalSince(first) > Self.patience, heard.timeIntervalSince(first) < Self.patience {
            return (waiting == 1 ? "1 cambio no ha llegado" : "\(waiting) cambios no han llegado") + " al Mac. Última noticia suya: \(last)"
        }
        return now.timeIntervalSince(heard) > Self.quiet ? "Sin noticias del Mac desde \(last): puede que esto no sea lo último" : nil
    }

    /// Why the Mac has not done yet what was changed here, as it says it («Tus listas tardan en contestar»). It goes on by itself, so only what
    /// has waited a while is told: the first of the orders, which the others wait for. nil as soon as it is done.
    public var waiting: String? {
        client.pending.first { client.waiting[$0.id] != nil && now().timeIntervalSince($0.at) > 15 }.flatMap { client.waiting[$0.id] }
    }

    /// Without `transport`, one in memory.
    public convenience init(store: AgendaStore, transport: SyncTransport? = nil, folder: URL, calendar: Calendar, now: @escaping () -> Date) throws {
        try self.init(store: store, transport: transport, files: { SyncFile(folder.appendingPathComponent($0 + ".json")) }, calendar: calendar, now: now)
    }
    init(store: AgendaStore, transport: SyncTransport?, files: (String) -> SyncStore, calendar: Calendar, now: @escaping () -> Date) throws {
        self.store = store; self.calendar = calendar; self.now = now; real = transport != nil
        sent = files("sent"); going = files("going")
        client = try SyncClient(transport: transport ?? MemorySyncTransport(), queue: files("queue"), photo: files("photo"), now: now)
        shown = client.picture
        if let data = try sent.load() { last = try SyncCoding.decode(Agenda.self, data) } else { last = try store.read(); try sent.save(SyncCoding.encode(last)) }
        // The app died between the two files: what had already left, or arrived, is not a change of here to send again.
        // Written by a version without marks, the number has to do.
        if let step = try going.load().flatMap({ try? SyncCoding.decode(Step.self, $0) }), try SyncCoding.encode(step.from) == SyncCoding.encode(last),
           try step.mark.map(client.saved) ?? step.next.map({ client.queueNext > $0 }) ?? (SyncCoding.encode(store.read()) == SyncCoding.encode(step.agenda)) { last = step.agenda; behind = true }
        // Files from before the hour of a date was kept: the photo already here has it.
        let whole = Self.timed(last, shown), photo = shown
        if whole != last { last = whole; behind = true }
        if let mine = try? store.read(), Self.timed(mine, photo) != mine { _ = try? store.update { $0 = Self.timed($0, photo) } }
    }
    private static func timed(_ agenda: Agenda, _ picture: SyncPicture) -> Agenda {
        var agenda = agenda
        for i in agenda.tasks.indices where agenda.tasks[i].time == nil {
            if let due = picture.tasks.first(where: { $0.id == agenda.tasks[i].id })?.due, due.day == agenda.tasks[i].due?.description { agenda.tasks[i].time = due.time }
        }
        return agenda
    }
    /// Written down before the agenda leaves (`next`: the number of its first order; `mark`: what its orders are saved with) or a new one from the Mac is put in the file. `from`: what it was before.
    private struct Step: Codable { var from: Agenda, agenda: Agenda, next: Int?, mark: String? }
    /// Pauses that began and ended since the last time (on the lock screen, with the app asleep): one the Mac never heard of would count as work.
    static func tangled(from old: Agenda, to new: Agenda) -> Bool {
        new.blocks.contains { block in
            guard !block.isEvent, let work = block.work else { return false }
            let was = old.block(block.id)?.work
            return (was?.end == nil || again(was, work)) && work.pauses.dropFirst(was?.pauses.count ?? 0).contains { $0.end != nil }
        }
    }
    /// Then everything measured since goes as it happened, each step an order, so the Mac takes one after the other.
    static func timeline(from old: Agenda, to new: Agenda, now: Date) -> [(ops: [SyncOp], title: String)] {
        var steps: [(at: Date, stops: Bool, op: SyncOp, title: String)] = []
        for block in new.blocks where !block.isEvent {
            let before = old.block(block.id), title = block.title
            // Another session than the one it had (`ops` takes that one away).
            let was = before?.work.flatMap { was in again(was, block.work) ? nil : was }
            guard block.work != was, !logged(block, before, now) else { continue }
            var list: [(at: Date, stops: Bool, op: SyncOp)] = []
            func start(_ at: Date) { list.append((at, false, .startWork(block: block.id, at: at))) }
            func pause(_ at: Date, _ since: Date?) { list.append((at, true, .pauseWork(block: block.id, title: title, since: since, at: at))) }
            func finish(_ at: Date, _ since: Date?) { list.append((at, true, .finishWork(block: block.id, title: title, since: since, at: at))) }
            guard let work = block.work else { if let was, was.end == nil { finish(now, was.pauses.last.map(\.end) ?? was.start); steps += list.map { ($0.at, $0.stops, $0.op, title) } }; continue }
            var known = was?.pauses.count ?? 0, since: Date? = work.start
            if let was, let ended = was.end {
                // «Deshacer» of having finished: from the end of the pause it left.
                let resumed = work.pauses.last { $0.end != nil }?.end.map { max($0, ended) } ?? now
                known = work.pauses.count - (work.pauses.last.map { $0.end == nil } == true ? 1 : 0); since = resumed; start(resumed)
            } else if let was, let last = was.pauses.last {
                since = last.end
                if last.end == nil, known <= work.pauses.count, let resumed = work.pauses[known - 1].end { start(resumed); since = resumed }
            } else if was == nil { start(work.start) }
            for pause_ in work.pauses.dropFirst(known) { pause(pause_.start, since); since = pause_.end; if let resumed = pause_.end { start(resumed) } }
            if let end = work.end, was?.end == nil || was!.end! < end { finish(end, beyond(before, work) ? nil : since) }
            // One after the other even within the same second.
            var last = Date.distantPast
            for step in list { let at = max(step.at, last.addingTimeInterval(0.001)); last = at; steps.append((at, step.stops, step.op, title)) }
        }
        return steps.enumerated().sorted { a, b in (a.element.at, a.element.stops ? 0 : 1, a.offset) < (b.element.at, b.element.stops ? 0 : 1, b.offset) }.map { ([$0.element.op], $0.element.title) }
    }
    /// Under way on the Mac past its time: how long he went on there only the Mac knows (it may be asleep since). It ends, and no hours are told.
    /// Not once it has been gone on with here (`resume`): those hours are this phone's, also when nothing left in between.
    private static func beyond(_ before: Block?, _ work: Work) -> Bool {
        guard let before, let was = before.work, was.end == nil, work.onMac == true, let end = work.end else { return false }
        return end > before.end
    }
    /// A session begun after the end of the one it had: not that one going on.
    private static func again(_ was: Work?, _ work: Work?) -> Bool { was?.end.flatMap { end in work.map { $0.start >= end } } ?? false }
    /// «Lo hice»: counted at the hour it had, without measuring it.
    private static func logged(_ block: Block, _ before: Block?, _ now: Date) -> Bool {
        guard let work = block.work, let before, before.work == nil else { return false }
        return work.end != nil && work.start == block.start && work.end == block.end && before.start == block.start && before.phase(at: now) == .missed
    }
    /// A block under way that ends sooner. Because of its pauses, with a meeting behind: it goes with the last of those steps, as after a single one, for
    /// the Mac to know why. Because he asked (a «+15 min» taken back): by itself (`asked`), also if he paused before it could leave.
    static func shorter(_ ops: [SyncOp], _ line: [(ops: [SyncOp], title: String)], from old: Agenda, to new: Agenda) -> (asked: [(ops: [SyncOp], title: String)], ops: [SyncOp], line: [(ops: [SyncOp], title: String)]) {
        func waited(_ work: Work) -> TimeInterval { work.pauses.reduce(0) { $0 + ($1.end?.timeIntervalSince($1.start) ?? 0) } }
        func pauses(_ op: SyncOp, _ id: String) -> Bool { if case .pauseWork(id, _, _, _) = op { true } else { false } }
        func starts(_ op: SyncOp, _ id: String) -> Bool { if case .startWork(id, _) = op { true } else { false } }
        var asked: [(ops: [SyncOp], title: String)] = [], rest: [SyncOp] = [], line = line
        for op in ops {
            guard case let .changeBlock(id, from, to) = op, to.start == from.start, to.end < from.end, let was = old.block(id)?.work, was.end == nil, let block = new.block(id), let work = block.work else { rest.append(op); continue }
            if waited(work) > waited(was), let last = line.lastIndex(where: { $0.ops.contains { pauses($0, id) || starts($0, id) } }) {
                line[last].ops.insert(op, at: starts(line[last].ops[0], id) ? 0 : line[last].ops.count)
            } else if waited(work) == waited(was), ops.contains(where: { pauses($0, id) }) { asked.append(([op], block.title)) } else { rest.append(op) }
        }
        return (asked, rest, line)
    }
    /// What is new goes by itself: something the Mac refuses never takes it along. The rest is one order, whole or not at all, and says all it is about.
    static func orders(_ ops: [SyncOp], from old: Agenda, to new: Agenda) -> [(ops: [SyncOp], title: String)] {
        func made(_ op: SyncOp) -> [String]? {
            switch op {
            case let .createTask(id, _, _, _), let .claimTask(id, _, _, _): [id]
            case let .createBlock(id, _, _, tasks): [id] + tasks.map(\.id)
            case let .addReminder(reminder): [reminder.id]
            case .setPlan(nil, _): op.touches
            case .note: op.touches
            default: nil
            }
        }
        var tied = Set<String>(), groups: [(ids: Set<String>, ops: [SyncOp])] = []
        for op in ops where made(op) == nil { tied.formUnion(op.touches) }
        // A block and the task it turns into, either way.
        for id in tied { if id.hasPrefix("t-") { tied.insert(String(id.dropFirst(2))) } else { tied.insert("t-" + id) } }
        // What is new and something else in the order speaks of goes with it.
        var grown = true
        while grown { grown = false; for op in ops { if let ids = made(op), !tied.isDisjoint(with: ids), !tied.isSuperset(of: ids) { tied.formUnion(ids); grown = true } } }
        var rest: [SyncOp] = []
        for op in ops {
            guard let ids = made(op).map(Set.init), tied.isDisjoint(with: ids) else { rest.append(op); continue }
            let near = groups.indices.filter { !groups[$0].ids.isDisjoint(with: ids) }
            let joined = (ids: near.reduce(ids) { $0.union(groups[$1].ids) }, ops: near.flatMap { groups[$0].ops } + [op])
            for index in near.reversed() { groups.remove(at: index) }
            groups.append(joined)
        }
        func title(_ ops: [SyncOp]) -> String {
            var words: [String] = []
            func say(_ text: String?) { if let text, !text.isEmpty, !words.contains(text) { words.append(text) } }
            for op in ops {
                switch op {
                case let .createTask(_, title, _, _), let .createBlock(_, title, _, _): say(title)
                case let .setTitle(_, _, title), let .claimTask(_, title, _, _): say(title)
                case let .editBlock(_, _, _, text): say(text.title)
                case let .addReminder(reminder), let .removeReminder(reminder): say(reminder.title)
                case let .setPlan(from, to): say(to?.title ?? from?.title)
                case .note: say("Tu respuesta a un aviso")
                default: for id in op.touches { say(new.task(id)?.title ?? old.task(id)?.title ?? new.block(id)?.title ?? old.block(id)?.title) }
                }
            }
            return words.joined(separator: " · ")
        }
        // «Lo hice» is refused when another session has those hours: by itself, or the task done with it would go back to the list.
        // Written down again at other hours, it goes with the ones it takes away: refused, those stay.
        let again = Set(rest.compactMap { if case let .unlogWork(id, _, _) = $0 { id } else { nil } })
        func alone(_ op: SyncOp) -> Bool { if case let .logWork(id, _, _) = op { !again.contains(id) } else { false } }
        let logs = rest.filter(alone).map { [$0] }
        rest.removeAll(where: alone)
        return (groups.map(\.ops) + (rest.isEmpty ? [] : [rest]) + logs).map { ($0, title($0)) }
    }
    public var failures: [Failure] { client.notices.map { Failure(id: $0.id, title: $0.title, reason: $0.reason, again: $0.order != nil) } }
    /// False: it could not be written, and it stays there.
    @discardableResult public func answer(_ failure: Failure, retry: Bool) -> Bool {
        do { if retry { return try client.retry(failure.id) != nil }; try client.dismiss(failure.id); return true } catch { return false }
    }
    /// `mine` without what has just been refused and has not been asked for again since, of the days the picture does not reach: nothing else would take it back.
    /// `taken`: what the Mac did take; asked for after a refusal, it is what counts.
    static func refused(_ mine: Agenda, _ orders: [SyncOrder], taken: [SyncOrder], waiting: Set<String>, _ picture: SyncPicture) -> Agenda {
        var mine = mine
        for (number, op) in orders.reversed().flatMap({ order in order.ops.reversed().map { (order.number, $0) } }) {
            if let id = placed(op), taken.contains(where: { $0.number > number && $0.ops.contains { newer($0, op, id) } }) { continue }
            switch op {
            case let .createBlock(id, _, _, _) where !waiting.contains(id): mine.blocks.removeAll { $0.id == id && $0.work == nil }
            case let .changeBlock(id, from, to) where !waiting.contains(id):
                if let i = mine.blocks.firstIndex(where: { $0.id == id && $0.work == nil && abs($0.start.timeIntervalSince(to.start)) < 60 && abs($0.end.timeIntervalSince(to.end)) < 60 }) { mine.blocks[i].start = from.start; mine.blocks[i].end = from.end }
            // Still there on the Mac. One already gone by may have been worked, and this does not say it: that one is not made up.
            case let .removeBlock(id, title, span, tasks) where !waiting.contains(id) && span.start >= picture.days.end && mine.block(id) == nil:
                let project = picture.tasks.first { task in !task.project.isEmpty && tasks.contains { $0.id == task.id } }?.project ?? ""
                mine.blocks.append(Block(id: id, title: title, project: project, start: span.start, end: span.end, tasks: tasks.map(\.id)))
            default: break
            }
        }
        return mine
    }
    /// `mine` with what is on its way done to its blocks. It is already so, except for what `refused` took back and has been asked for again («Repetir»):
    /// once taken, nothing else would say it of the days the picture does not reach.
    static func redone(_ mine: Agenda, _ pending: [SyncOrder]) -> Agenda {
        var mine = mine
        for op in pending.flatMap(\.ops) {
            switch op {
            case let .changeBlock(id, _, to): if let i = mine.blocks.firstIndex(where: { $0.id == id && $0.work == nil }) { mine.blocks[i].start = to.start; mine.blocks[i].end = to.end }
            case let .removeBlock(id, _, _, _): mine.blocks.removeAll { $0.id == id }
            default: break
            }
        }
        return mine
    }

    /// The block an order puts somewhere or takes away: what `refused` takes back.
    private static func placed(_ op: SyncOp) -> String? { switch op { case let .createBlock(id, _, _, _), let .changeBlock(id, _, _), let .removeBlock(id, _, _, _): id; default: nil } }
    /// Taken by the Mac, `new` says more of that block than the refusal of `old`. Not of one it did not make: only making it again does.
    private static func newer(_ new: SyncOp, _ old: SyncOp, _ id: String) -> Bool {
        switch new {
        case .createBlock(id, _, _, _): return true
        case .changeBlock(id, _, _), .removeBlock(id, _, _, _): if case .createBlock = old { return false } else { return true }
        default: return false
        }
    }

    /// After each change here, and when the app comes to the front.
    public func sync() async {
        do {
            try send()
            await client.sync(); asked = now()
            try bring()
        } catch {} // Still on disk: the next pass tries again.
    }
    /// It is so even if it cannot be written now: `going` says it when the app opens again.
    private func remember(_ agenda: Agenda) throws { last = agenda; behind = true; try sent.save(SyncCoding.encode(agenda)); behind = false }
    /// `going` speaks of the step after the one `sent` has: that one goes first if it could not be written.
    private func leaving(_ agenda: Agenda, next: Int?, mark: String? = nil) throws { if behind { try remember(last) }; try going.save(SyncCoding.encode(Step(from: last, agenda: agenda, next: next, mark: mark))) }
    private func send() throws {
        var agenda = try store.read()
        // The file began again from nothing: that is not Ángel deleting everything. What was there comes back, with what was written since.
        if agenda.lost == true, last != agenda {
            agenda = try store.update { a in
                if !(last.tasks.isEmpty && last.blocks.isEmpty && last.reminders.isEmpty) { a.recovered = .distantFuture }
                a.tasks += last.tasks.filter { a.task($0.id) == nil }; a.blocks += last.blocks.filter { a.block($0.id) == nil }
                a.reminders += last.reminders.filter { old in !a.reminders.contains { $0.id == old.id } }; if let old = last.answers { a.answers = old.merging(a.answers ?? [:]) { $1 } }; a.lost = nil
            }
        }
        guard agenda != last else { return }
        let now = now(), tangled = Self.tangled(from: last, to: agenda), all = Self.ops(from: last, to: agenda, seen: shown, now: now, sessions: !tangled, calendar)
        let (asked, ops, line) = Self.shorter(all, tangled ? Self.timeline(from: last, to: agenda, now: now) : [], from: last, to: agenda)
        let orders = asked + (ops.isEmpty ? [] : Self.orders(ops, from: last, to: agenda)) + line
        if !orders.isEmpty {
            let mark = UUID().uuidString
            try leaving(agenda, next: client.queueNext, mark: mark)
            try client.perform(all: orders, mark: mark).forEach { shown.apply($0) }
        }
        try remember(agenda)
    }
    private func bring() throws {
        guard client.photoAt != nil else { return }
        var mine: Agenda?
        try store.update { a in
            // Something changed meanwhile: it goes out first, in the next pass.
            guard a == last else { return }
            let waiting = Set(client.pending.flatMap(\.ops).flatMap(\.touches)), fresh = client.notices.filter { a.takenBack?.contains($0.id) != true }.compactMap(\.order)
            let mended = Self.redone(Self.refused(a, fresh, taken: client.taken, waiting: waiting, client.picture), client.pending)
            var new = Self.agenda(client.picture, over: mended, waiting: waiting, now: now(), calendar)
            // One with another change of its block still on its way has not been taken back yet: it is, or not, once that one is answered.
            let held = Set(fresh.filter { $0.ops.contains { Self.placed($0).map(waiting.contains) ?? false } }.map(\.id)), back = client.notices.map(\.id).filter { !held.contains($0) }
            new.takenBack = back.isEmpty ? nil : back
            if new != a { try leaving(new, next: nil) }
            a = new; mine = new
        }
        if let mine {
            // Of what the picture no longer shows, what is known of it.
            let new = client.picture; shown.blocks.removeAll { old in new.blocks.contains { $0.id == old.id } || mine.block(old.id) == nil }
            shown.blocks += new.blocks; shown.tasks = new.tasks; shown.work = new.work; shown.days = new.days; shown.answers = new.answers; shown.repeats = new.repeats; shown.free = new.free
            try remember(mine)
        }
    }

    /// The last day the Mac's picture covers. nil: none has come.
    public var lastDay: Day? { client.photoAt == nil ? nil : Day(client.picture.days.end.addingTimeInterval(-1), calendar) }

    // MARK: Out

    /// The changes that lead from one agenda to the other, over the Mac's picture the first came from.
    /// `sessions`: with what was measured; without it, `timeline` tells it.
    static func ops(from old: Agenda, to new: Agenda, seen: SyncPicture, now: Date, sessions: Bool = true, _ calendar: Calendar = .current) -> [SyncOp] {
        var tasks: [SyncOp] = [], stops: [SyncOp] = [], blocks: [SyncOp] = [], starts: [SyncOp] = [], begun: [(at: Date, ops: [SyncOp])] = [], rest: [SyncOp] = []
        func due(_ task: TaskEntry) -> SyncDue? { task.due.map { SyncDue(day: $0.description, time: task.time) } }
        // `seen` adds what the agenda leaves out: the end of a block that finished early.
        func seenDue(_ task: TaskEntry) -> SyncDue? { seen.tasks.first { $0.id == task.id }.map(\.due) ?? due(task) }
        // It goes to another day at the hour it had, that this phone does not show. By itself, not to today at one already past (as on the Mac); with its block, always.
        let clock = calendar.dateComponents([.hour, .minute], from: now), passed = String(format: "%02d:%02d", clock.hour!, clock.minute!), today = Day(now, calendar)
        func moved(_ task: TaskEntry, _ before: TaskEntry) -> SyncDue? {
            task.due.map { day in
                let block = new.blocks.contains { $0.tasks.contains(task.id) && Day($0.start, calendar) == day }
                return SyncDue(day: day.description, time: (task.time ?? seenDue(before)?.time).flatMap { !block && day == today && $0 <= passed ? nil : $0 })
            }
        }
        func inside(_ block: Block, _ agenda: Agenda) -> [SyncBlockTask] { block.tasks.compactMap { agenda.task($0) }.map { SyncBlockTask(id: $0.id, title: $0.title, done: $0.done) } }
        func slipped(_ work: Work?) -> TimeInterval { work?.pauses.reduce(0) { $0 + ($1.end?.timeIntervalSince($1.start) ?? 0) } ?? 0 }
        func seenSpan(_ block: Block) -> SyncSpan { seen.blocks.first { $0.id == block.id }?.span ?? SyncSpan(start: block.start, end: block.end.addingTimeInterval(-slipped(block.work))) }
        func since(_ work: Work) -> Date? { work.pauses.last.map(\.end) ?? work.start }

        for task in new.tasks {
            let nobodys = old.task(task.id) == nil ? old.free?.first { $0.id == task.id } : nil
            // Taken: it was there already, and only what he changed besides is said.
            if let nobodys { tasks.append(.claimTask(id: task.id, title: nobodys.task.title, backlog: nobodys.backlog, taken: true)) }
            guard let before = old.task(task.id) ?? nobodys?.task else {
                // To a Mac from before it is said in its name: it would make it once, and nobody would know.
                let rule = task.rule.flatMap { TaskRule($0) }, knows = seen.repeats == true, said = knows ? "" : rule.map { " (\($0.spanish))" } ?? ""
                let detail = SyncTaskDetail(project: task.project.isEmpty ? nil : task.project, priority: task.priority, link: task.link?.absoluteString, repeats: knows ? rule?.text : nil)
                tasks.append(.createTask(id: task.id, title: task.title.hasSuffix(said) ? task.title : task.title + said, due: due(task), detail: detail == SyncTaskDetail() ? nil : detail))
                if task.done { rest.append(.completeTask(id: task.id, done: true)) }
                continue
            }
            if task.due != before.due { rest.append(.setDue(task: task.id, from: seenDue(before), to: moved(task, before))) }
            // Moved by hand, or back where it was. With another day and nothing else, the day says it.
            if task.bucket != before.bucket, task.due == before.due || task.bucket != nil {
                let was = old.bucket(before, at: now, calendar), to = task.bucket ?? new.bucket(task, at: now, calendar)
                rest.append(.placeTask(id: task.id, title: task.title, from: was.rawValue, to: to.rawValue))
            }
            if task.title != before.title { rest.append(.setTitle(task: task.id, from: before.title, to: task.title)) }
            if task.priority != before.priority { rest.append(.setPriority(task: task.id, title: task.title, from: before.priority ?? 4, to: task.priority ?? 4)) }
            if task.done != before.done { rest.append(.completeTask(id: task.id, done: task.done)) }
        }
        let gone = Set(new.removed ?? [])
        for one in new.free ?? [] where new.task(one.id) == nil && old.task(one.id) != nil { tasks.append(.claimTask(id: one.id, title: one.task.title, backlog: one.backlog, taken: false)) }
        for task in old.tasks where new.task(task.id) == nil && gone.contains(task.id) && new.free?.contains(where: { $0.id == task.id }) != true { rest.append(.deleteTask(id: task.id, title: task.title, due: seenDue(task))) }

        for block in old.blocks where !block.isEvent && new.block(block.id) == nil && gone.contains(block.id) {
            blocks.append(.removeBlock(id: block.id, title: block.title, span: seenSpan(block), tasks: inside(block, old)))
        }
        for block in new.blocks where !block.isEvent {
            let before = old.block(block.id)
            if before == nil { blocks.append(.createBlock(id: block.id, title: block.title, span: SyncSpan(start: block.start, end: block.end), tasks: inside(block, new))) }
            if let before, before.title != block.title || before.tasks != block.tasks {
                let old = SyncBlockText(title: before.title, tasks: inside(before, old)), new = SyncBlockText(title: block.title, tasks: inside(block, new))
                if old.title != new.title || old.tasks.map(\.id) != new.tasks.map(\.id) { blocks.append(.editBlock(id: block.id, at: seenSpan(before).start, from: old, to: new)) }
            }
            let was = before?.work, work = block.work, open = work != nil && work!.end == nil
            if let old = was?.stretches, let next = work?.stretches, old != next {
                for part in next {
                    guard let prior = old.first(where: { $0.session == part.session && $0.index == part.index }), prior != part else { continue }
                    let from = SyncStretch(session: prior.session, index: prior.index, start: prior.start, end: prior.end)
                    rest.append(.correctTime(block: block.id, from: from, start: part.start, end: part.end))
                }
                continue
            }
            if let before, !(work?.end != nil || was?.end != nil) {
                // The Mac's countdown already stops in a pause, so the time a pause pushed is not a change of hours.
                let span = seenSpan(before), later = block.end.timeIntervalSince(before.end) - (slipped(work) - slipped(was))
                let to = was == nil ? SyncSpan(start: block.start, end: block.end.addingTimeInterval(-slipped(work)))
                    : SyncSpan(start: span.start.addingTimeInterval(block.start.timeIntervalSince(before.start)), end: span.end.addingTimeInterval(later))
                if to != span { blocks.append(.changeBlock(id: block.id, from: span, to: to)) }
            }
            for pause in work?.pauses ?? [] {
                guard let previous = was?.pauses.first(where: { $0.start == pause.start }),
                      pause.name != previous.name || pause.register != previous.register else { continue }
                rest.append(.describePause(block: block.id, start: pause.start, from: previous.name, to: pause.name, register: pause.register == true))
            }
            guard work != was else { continue }
            // Begun at another hour and already ended: the block is there now.
            if was == nil, work?.end != nil, let before, before.start != block.start { blocks.append(.changeBlock(id: block.id, from: seenSpan(before), to: SyncSpan(start: block.start, end: block.start.addingTimeInterval(before.end.timeIntervalSince(before.start))))) }
            // «Lo hice» undone, and then measured for real.
            let relogged = again(was, work)
            if relogged, let was { blocks.append(.unlogWork(block: block.id, title: block.title, span: SyncSpan(start: was.start, end: was.end!))) }
            guard sessions || logged(block, before, now) || was?.end != nil && work == nil else { continue }
            switch (was, work) {
            case (nil, let work?) where logged(block, before, now):
                starts.append(.logWork(block: block.id, title: block.title, span: SyncSpan(start: work.start, end: work.end!)))
            case (nil, let work?):
                var list: [SyncOp] = [.startWork(block: block.id, at: work.start)]
                if let end = work.end { list.append(.finishWork(block: block.id, title: block.title, since: work.start, at: end)) }
                else if let pause = work.pauses.last { list.append(.pauseWork(block: block.id, title: block.title, since: work.start, at: pause.start)) }
                begun.append((work.start, list))
            case (let was?, let work?) where was.end == nil && !open:
                // Ended in the pause the Mac already knew: no hours are left to tell.
                let paused = since(was) == nil && work.pauses.count < was.pauses.count
                stops.append(.finishWork(block: block.id, title: block.title, since: paused || beyond(before, work) ? nil : since(work), at: work.end!))
            case (_?, let work?) where relogged:
                var list: [SyncOp] = [.startWork(block: block.id, at: work.start)]
                if let end = work.end { list.append(.finishWork(block: block.id, title: block.title, since: work.start, at: end)) }
                else if let pause = work.pauses.last { list.append(.pauseWork(block: block.id, title: block.title, since: work.start, at: pause.start)) }
                begun.append((work.start, list))
            // «Deshacer» of having finished; perhaps paused, or ended again, before this could leave.
            case (let was?, let work?) where was.end != nil && open:
                let resumed = work.pauses.last { $0.end != nil }?.end
                starts.append(.startWork(block: block.id, at: resumed.map { max($0, was.end!) } ?? now))
                if let pause = work.pauses.last, pause.end == nil { starts.append(.pauseWork(block: block.id, title: block.title, since: resumed, at: pause.start)) }
            case (let was?, let work?) where was.end != nil && work.end! > was.end!:
                stops.append(.finishWork(block: block.id, title: block.title, since: max(since(work) ?? was.end!, was.end!), at: work.end!))
            case (let was?, nil):
                stops.append(was.end == nil ? .finishWork(block: block.id, title: block.title, since: since(was), at: now) : .unlogWork(block: block.id, title: block.title, span: SyncSpan(start: was.start, end: was.end!)))
            case (let was?, let work?) where open:
                if let pause = work.pauses.last, pause.end == nil, work.pauses.count > was.pauses.count {
                    stops.append(.pauseWork(block: block.id, title: block.title, since: work.pauses.count > 1 ? work.pauses[work.pauses.count - 2].end : work.start, at: pause.start))
                }
                else if since(was) == nil, work.pauses.count == was.pauses.count, let resumed = since(work) { starts.append(.startWork(block: block.id, at: resumed)) }
            default: break
            }
        }
        func reminder(_ r: Reminder) -> SyncReminder { SyncReminder(id: r.id, title: r.title, due: SyncDue(day: r.day.description, time: r.minutes.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) }), yearly: r.yearly) }
        func whole(_ plan: Reminder, _ agenda: Agenda) -> SyncReminder {
            var day = reminder(plan); day.until = plan.until?.description
            day.tasks = (plan.tasks ?? []).map { id in agenda.task(id).map { SyncBlockTask(id: id, title: $0.title, done: $0.done) } ?? SyncBlockTask(id: id, title: "", done: true) }
            return day
        }
        func plans(_ agenda: Agenda) -> [Reminder] { (agenda.reminders + (agenda.further ?? [])).filter(\.isPlan) }
        let were = Dictionary(plans(old).map { ($0.id, $0) }) { a, _ in a }, are = Dictionary(plans(new).map { ($0.id, $0) }) { a, _ in a }
        rest += were.keys.sorted().filter { are[$0] == nil && gone.contains($0) }.map { .setPlan(from: whole(were[$0]!, old), to: nil) }
        rest += are.keys.sorted().filter { were[$0] != are[$0] }.map { .setPlan(from: were[$0].map { whole($0, old) }, to: whole(are[$0]!, new)) }
        let old = old.withoutPlans, new = new.withoutPlans
        rest += old.reminders.filter { old in !new.reminders.contains(old) && (gone.contains(old.id) || new.reminders.contains { $0.id == old.id }) }.map { .removeReminder(reminder($0)) } + new.reminders.filter { !old.reminders.contains($0) }.map { .addReminder(reminder($0)) }
        // Also the ones from before the Mac kept them; to one that does not, nothing.
        // What he says of a contact's birthday stays on this phone.
        if let kept = seen.answers {
            rest += (new.answers ?? [:]).mapValues(\.code).filter { kept[$0.key] != $0.value && !$0.key.hasPrefix(Person.prefix) }.sorted { $0.key < $1.key }.map { .note(key: $0.key, value: $0.value) }
            // Taken back with «Deshacer»: kept there, it would come back with the next picture.
            rest += (old.answers ?? [:]).keys.filter { new.answers?[$0] == nil && !(kept[$0] ?? "").isEmpty && !$0.hasPrefix(Person.prefix) }.sorted().map { .note(key: $0, value: "") }
        }
        // One after the other, as they were.
        return tasks + stops + blocks + begun.sorted { $0.at < $1.at }.flatMap(\.ops) + starts + rest
    }

    // MARK: In

    /// The Mac's picture as this phone's agenda. `mine` gives what the picture leaves out: other days, where the pauses were, and the blocks of `waiting`:
    /// yesterday's moved to today is nowhere until the Mac answers.
    static func agenda(_ picture: SyncPicture, over mine: Agenda, waiting: Set<String> = [], now: Date, _ calendar: Calendar) -> Agenda {
        func entry(_ task: SyncTask) -> TaskEntry {
            var entry = TaskEntry(id: task.id, title: task.title, project: task.project, due: task.due.flatMap { Day($0.day) }, priority: task.priority < 4 ? task.priority : nil, done: task.done, link: task.link.flatMap(URL.init), repeats: task.repeats, time: task.due?.time, origin: task.origin)
            entry.bucket = task.bucket.flatMap(TaskBucket.init(rawValue:)); entry.worked = task.worked
            return entry
        }
        var tasks = picture.tasks.filter { !$0.later }.map(entry)
        let blocks = picture.blocks.map { b -> Block in
            for t in b.tasks where !tasks.contains(where: { $0.id == t.id }) { tasks.append(TaskEntry(id: t.id, title: t.title, project: b.project, done: t.done)) }
            var block = Block(id: b.id, title: b.title, project: b.project, start: b.span.start, end: b.busyUntil, isEvent: !b.own, tasks: b.tasks.map(\.id), join: b.meet.flatMap(URL.init))
            if let work = picture.work, work.block == b.id {
                let left = work.target.map { max(60, $0 - work.done) } ?? Int(b.span.duration)
                // It says how much was worked before, not when: at the beginning, and the rest was pause. Without it the pause would count as work, here
                // and, on ending it here, on the Mac.
                let start = min(b.span.start, work.since ?? now), paused = start.addingTimeInterval(Double(work.done))
                // Begun here, it still ends by this clock.
                let here = mine.block(b.id)?.work.map { $0.end == nil && $0.onMac != true } ?? false
                defer { if !here { block.work?.onMac = true } }
                if let since = work.since {
                    block.work = Work(start: start, pauses: since.timeIntervalSince(paused) > 1 ? [Pause(start: paused, end: since)] : []); block.end = since.addingTimeInterval(Double(left))
                } else {
                    block.work = Work(start: start, pauses: [Pause(start: min(paused, now))]); block.end = min(paused, now).addingTimeInterval(Double(left))
                }
            } else if b.finished { block.work = Work(start: b.span.start, end: b.busyUntil, counted: Double(b.worked)) }
            // The same session measured here: its own cuts and hours are finer.
            // One of the Mac that has ended there has ended: this file still has it open.
            if let own = mine.block(b.id), let ours = own.work, ours.onMac != true || block.work?.end == nil, own.phase(at: now) == block.phase(at: now), abs(own.start.timeIntervalSince(block.start)) < 60,
               abs(own.end.timeIntervalSince(block.end)) < 90, own.phase(at: now) != .done || abs(own.workedTime(at: now) - block.workedTime(at: now)) < 90 {
                block.start = own.start; block.end = own.end; block.work = own.work
            }
            if let cuts = b.pauses, let start = b.measuredStart, block.work != nil, !waiting.contains(b.id) {
                let left = block.remaining(at: now)
                if b.finished, let end = b.workedUntil, end > start {
                    block.end = end
                    block.work?.end = end
                }
                block.work?.stretches = b.stretches?.map { WorkStretch(session: $0.session, index: $0.index, start: $0.start, end: $0.end) }
                block.work?.start = start
                block.work?.pauses = cuts.map { cut in
                    var pause = Pause(start: cut.start, end: cut.end)
                    pause.name = cut.name
                    return pause
                }
                if let stop = block.openPause?.start, let work = picture.work, work.block == b.id {
                    block.end = stop.addingTimeInterval(work.target.map { Double(max(0, $0 - work.done)) } ?? left)
                }
            }
            return block
        }
        // A task that waits for the Mac to reopen it is nowhere in the picture yet.
        for task in mine.tasks where waiting.contains(task.id) && !task.done && !tasks.contains(where: { $0.id == task.id }) && !picture.tasks.contains(where: { $0.id == task.id }) { tasks.append(task) }
        var beyond = mine.blocks.filter { b in !blocks.contains { $0.id == b.id } && (waiting.contains(b.id) || !(b.start >= picture.days.start && b.start < picture.days.end)) }
        // Of another day and still going on here: only if the Mac says so too.
        for i in beyond.indices where beyond[i].work != nil && beyond[i].work!.end == nil && !waiting.contains(beyond[i].id) && picture.work?.block != beyond[i].id {
            let end = max(beyond[i].work!.start, min(beyond[i].openPause?.start ?? now, beyond[i].end))
            if beyond[i].openPause != nil { beyond[i].work!.pauses.removeLast() }
            beyond[i].work!.end = end; beyond[i].end = end
        }
        beyond.removeAll { b in !waiting.contains(b.id) && b.end > picture.days.start && b.start < picture.days.end }
        // Every open task is in the picture, also the ones that wait beyond its days, as it is there and with what is on its way: the date that went with
        // a block comes back if it is refused. One that is not has been done or deleted there.
        for id in beyond.flatMap(\.tasks) where !tasks.contains(where: { $0.id == id }) {
            let there = picture.tasks.first { $0.id == id }
            guard var task = there.map(entry) ?? mine.task(id) else { continue }
            if there == nil, !waiting.contains(id) { task.done = true }
            tasks.append(task)
        }
        func dates(_ list: [SyncReminder]) -> [Reminder] { list.compactMap { r in Day(r.due.day).map { Reminder(id: r.id, title: r.title, day: $0, minutes: r.due.time.flatMap(CaptureParserReader.minutes), yearly: r.yearly, until: r.until.flatMap { Day($0) }, tasks: r.yearly ? nil : r.tasks?.map(\.id)) } } }
        // How often, only the phone that wrote it knows. Whether it does come back, its origin says.
        for i in tasks.indices { tasks[i].rule = mine.task(tasks[i].id)?.rule }
        var agenda = Agenda(tasks: tasks, blocks: blocks + beyond, reminders: dates(picture.reminders))
        agenda.free = picture.free.map { list in list.filter { one in !tasks.contains { $0.id == one.id } }.map { FreeTask(task: entry($0), backlog: $0.backlog == true, about: $0.about, page: $0.page.flatMap(URL.init)) } }
        // Done, it is no longer among the open ones, and its plan still says it was for that.
        for one in (picture.reminders + (picture.further ?? [])).flatMap({ $0.tasks ?? [] }) where one.done && agenda.task(one.id) == nil { agenda.tasks.append(TaskEntry(id: one.id, title: one.title, done: true)) }
        agenda.further = picture.further.map(dates); agenda.unclear = mine.unclear; agenda.later = mine.later; agenda.recovered = mine.recovered
        // The phone's own go first: the Mac only gives them back to one that began again.
        agenda.answers = picture.answers.map { $0.compactMapValues(AheadAnswer.init(code:)).merging(mine.answers ?? [:]) { $1 } }.flatMap { $0.isEmpty ? nil : $0 } ?? mine.answers
        agenda.reader = picture.reader.map { CaptureReader(url: $0.url, key: $0.key) } ?? mine.reader
        agenda.mac = picture.alerts?.map { MacNotice(block: $0.block, start: $0.start, given: $0.given, since: $0.since) }
        if let work = picture.work, let since = work.since, !picture.blocks.contains(where: { $0.id == work.block }) {
            // One that only counts up says no end: three hours, so that a Mac gone quiet does not silence the day.
            agenda.macWorksUntil = since.addingTimeInterval(work.target.map { Double($0 - work.done) } ?? 3 * 3600)
        }
        return agenda
    }
}
private extension Agenda {
    /// What is said one by one: the plans go whole (`setPlan`).
    var withoutPlans: Agenda { var agenda = self; agenda.reminders.removeAll(where: \.isPlan); return agenda }
}

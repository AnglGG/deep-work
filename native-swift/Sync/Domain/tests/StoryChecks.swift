import Foundation
@testable import SyncDomain

/// A phone and Claude, each with its queue, against one Mac: everything that can go wrong, at random, and then calm.
@MainActor final class Story {
    final class Client {
        var phone: SyncClient, disk: Disk, photos: Disk, line: Line, skew: TimeInterval, orders: [SyncOrder] = []
        init(_ phone: SyncClient, _ disk: Disk, _ photos: Disk, _ line: Line, _ skew: TimeInterval) { self.phone = phone; self.disk = disk; self.photos = photos; self.line = line; self.skew = skew }
    }
    var dice: Dice, world = World(), deskDisk = Disk(), desk: SyncDesk!, clients: [Client] = [], shelves: [MemorySyncTransport] = [], lines: [Line] = []
    let calm: Bool
    var rough = true, serial = 0, clock = at(9), retried: [String: String] = [:], logged: [String: SyncSpan] = [:], stats = [String: Int]()
    /// Where a story starts: an ordinary morning, a minute before the day or the year changes, and the nights Spain changes the clock.
    static let starts = ["2026-12-21T09:00:00+01:00", "2026-12-21T22:40:00+01:00", "2026-12-31T23:10:00+01:00", "2027-03-28T00:20:00+01:00", "2027-10-31T00:50:00+02:00", "2027-10-31T22:30:00+01:00"]
    static let zones = ["Europe/Madrid", "Atlantic/Canary", "America/New_York", "Asia/Tokyo"]
    /// `calm`: one phone, nobody else touching anything, no refusals; only the network and the processes fail.
    init(_ seed: Int, calm: Bool) throws {
        dice = Dice(seed); self.calm = calm
        clock = ISO8601DateFormatter().date(from: Self.starts[seed % Self.starts.count])!; world.clock = clock
        for i in 0..<6 { world.tasks["t\(i)"] = SyncTask(id: "t\(i)", title: "Tarea \(i)", project: "P", due: i % 2 == 0 ? SyncDue(day: "2026-12-2\(i)") : nil, priority: i % 4 + 1) }
        for i in 0..<4 { world.blocks["b\(i)"] = SyncBlock(id: "b\(i)", title: "Bloque \(i)", span: spot(10 + Double(i) * 2, 11 + Double(i) * 2), own: i != 3, tasks: i == 0 ? [SyncBlockTask(id: "t5", title: "Tarea 5")] : []) }
        for _ in 0..<(calm ? 1 : 2) {
            let shelf = MemorySyncTransport(); shelves.append(shelf)
            shelf.fault = { [unowned self] in guard rough, dice.chance(30) else { return .none }; return [.lost, .answerLost, .partial][dice.roll(3)] }
            shelf.disorder = { [unowned self] list in guard rough else { return list }; var list = list; if let extra = list.randomElement(using: &dice) { list.append(extra) }; return list.shuffled(using: &dice) }
            let disk = Disk(), photos = Disk(), line = Line(shelf), skew = TimeInterval(dice.roll(1200) - 600)
            let client = Client(try SyncClient(transport: line, queue: disk, photo: photos, now: { [unowned self] in clock.addingTimeInterval(skew) }), disk, photos, line, skew)
            disk.next = { [unowned self] in guard rough else { return .fine }; return dice.chance(3) ? .writesAndDies : dice.chance(3) ? .fails : .fine }
            photos.next = { [unowned self] in rough && dice.chance(20) ? .fails : .fine }
            clients.append(client)
        }
        deskDisk.next = { [unowned self] in guard rough else { return .fine }; return dice.chance(4) ? .writesAndDies : dice.chance(3) ? .fails : .fine }
        deskDisk.died = { [unowned self] in kill() }
        world.diesAfter = { [unowned self] in rough && dice.chance(5) }
        world.died = { [unowned self] in kill() }
        if !calm { world.refuses = { [unowned self] op in
            guard rough else { return nil }
            if dice.chance(4) { return .refused("Google no lo aceptó") }
            return dice.chance(5) ? .later("Google no responde") : nil
        } }
        try restartDesk()
    }
    func kill() { world.dead = true; deskDisk.dead = true; lines.forEach { $0.dead = true }; stats["muertes del Mac", default: 0] += 1 }
    func restartDesk() throws {
        world.dead = false; deskDisk.dead = false; lines = shelves.map { Line($0) }
        let names = ["icloud", "local"], transports = Dictionary(uniqueKeysWithValues: lines.enumerated().map { (names[$0.offset], $0.element as SyncTransport) })
        desk = nil
        while desk == nil { desk = try? SyncDesk(transports: transports, store: deskDisk, host: world, now: { [unowned self] in clock }); if deskDisk.dead { deskDisk.dead = false; world.dead = false; lines.forEach { $0.dead = false } } }
    }
    func restart(_ client: Client, _ index: Int) throws {
        client.line.dead = true
        client.line = Line(shelves[index]); let skew = client.skew
        // It may die opening too: nothing goes on in a dead app, it is opened again, as the Mac's.
        repeat { client.disk.dead = false; client.phone = try SyncClient(transport: client.line, queue: client.disk, photo: client.photos, now: { [unowned self] in clock.addingTimeInterval(skew) }) } while client.disk.dead
        stats["muertes del cliente", default: 0] += 1
    }
    /// `SYNC_TRACE=1` with `--stories calm|both SEED SEED+1` tells the story step by step on stderr.
    static let traced = ProcessInfo.processInfo.environment["SYNC_TRACE"] != nil
    func trace(_ what: @autoclosure () -> String) { if Self.traced { fputs("\(world.calendar.timeZone.identifier) \(clock.formatted(.iso8601)) \(what())\n", stderr) } }
    func adopt(_ client: Client) { if let last = client.phone.pending.last, !client.orders.contains(where: { $0.id == last.id }) { client.orders.append(last) } }
    /// The end of a session can be undone while its block is there to see: yesterday's is no longer in the photo.
    func onScreen(_ order: SyncOrder, _ client: Client) -> Bool {
        order.ops.allSatisfy { op in switch op { case let .finishWork(id, _, _, _), let .pauseWork(id, _, _, _): client.phone.picture.blocks.contains { $0.id == id }; default: true } }
    }
    func due() -> SyncDue? { dice.chance(25) ? nil : SyncDue(day: "2026-12-\(20 + dice.roll(9))", time: dice.chance(20) ? "10:00" : nil) }
    /// Hours of the Mac's today.
    func spot(_ a: Double, _ b: Double) -> SyncSpan { SyncSpan(start: world.today.addingTimeInterval(a * 3600), end: world.today.addingTimeInterval(b * 3600)) }
    func hours() -> SyncSpan { let a = 8 + Double(dice.roll(140)) / 4; return spot(a, a + Double(1 + dice.roll(8)) / 4) }
    /// No client moves what it sees begun: only its end changes.
    func placed(_ block: SyncBlock, _ to: SyncSpan, _ picture: SyncPicture) -> SyncSpan {
        picture.work?.block == block.id ? SyncSpan(start: block.span.start, end: block.span.start.addingTimeInterval(to.duration)) : to
    }

    func gesture(_ client: Client) -> ([SyncOp], [SyncReading]) {
        let picture = client.phone.picture, now = clock.addingTimeInterval(client.skew)
        let task = picture.tasks.filter { !$0.done }.randomElement(using: &dice), block = picture.blocks.filter(\.movable).randomElement(using: &dice)
        serial += 1; let id = "n\(serial)"
        /// Begun now, at this hour: what is not begun yet comes with it, as on the iPhone. Every other time, without spending the dice: the stories
        /// there were stay as they were.
        func begin(_ block: SyncBlock) -> [SyncOp] {
            let start = SyncOp.startWork(block: block.id, at: now)
            guard !block.finished, block.worked == 0, serial.isMultiple(of: 2) else { return [start] }
            return [.changeBlock(id: block.id, from: block.span, to: SyncSpan(start: now, end: now.addingTimeInterval(block.span.duration))), start]
        }
        func one() -> [SyncOp] {
            switch dice.roll(20) {
            case 12, 13: return task.map { [.setTitle(task: $0.id, from: $0.title, to: "Nombre \(serial)")] } ?? []
            case 14: let to = 1 + dice.roll(4); return task.map { [.setPriority(task: $0.id, title: $0.title, from: $0.priority, to: to)] } ?? []
            case 15, 16:
                guard let block = picture.blocks.filter(\.own).randomElement(using: &dice) else { return [] }
                var text = SyncBlockText(title: block.title, tasks: block.tasks); let old = text
                if dice.chance(60) { text.title = "Bloque nuevo \(serial)" }
                if dice.chance(40), !text.tasks.isEmpty { text.tasks.remove(at: dice.roll(text.tasks.count)) }
                if dice.chance(60), let task, !text.tasks.contains(where: { $0.id == task.id }) { text.tasks.append(SyncBlockTask(id: task.id, title: task.title)) }
                return text == old ? [] : [.editBlock(id: block.id, at: block.span.start, from: old, to: text)]
            case 17: return task.map { [.deleteTask(id: $0.id, title: $0.title, due: $0.due)] } ?? []
            case 18: return picture.reminders.randomElement(using: &dice).map { [.removeReminder($0)] } ?? []
            case 19:
                // «Lo hice», and its «Deshacer» as the iPhone sends it: by itself, without naming the order.
                if let block = picture.blocks.first(where: { $0.finished && logged[$0.id] == $0.span && $0.worked == Int($0.span.duration) }), dice.chance(50) { logged[block.id] = nil; return [.unlogWork(block: block.id, title: block.title, span: block.span)] }
                guard let block = picture.blocks.filter({ $0.own && !$0.finished && $0.worked == 0 && $0.span.end <= now && picture.work?.block != $0.id }).randomElement(using: &dice) else { return [] }
                logged[block.id] = block.span; return [.logWork(block: block.id, title: block.title, span: block.span)]
            case 0, 1, 2: return [.createTask(id: id, title: "Apunte \(serial)", due: due())]
            case 3: return task.map { [.completeTask(id: $0.id, done: true)] } ?? []
            case 4: return picture.doneToday.randomElement(using: &dice).map { [.completeTask(id: $0.id, done: false)] } ?? []
            case 5: let to = due(); return task.map { [.setDue(task: $0.id, from: $0.due, to: to)] } ?? []
            case 6: return [.createTask(id: id, title: "Apunte \(serial)", due: nil), .createBlock(id: id + "b", title: "Apunte \(serial)", span: hours(), tasks: [SyncBlockTask(id: id, title: "Apunte \(serial)")])]
            case 7: let to = hours(); return block.map { [.changeBlock(id: $0.id, from: $0.span, to: placed($0, to, picture))] } ?? []
            // Time worked in a block keeps it on the Mac, and on the iPhone too.
            case 8: return block.flatMap { block in block.worked > 0 || block.finished || picture.work?.block == block.id ? nil : block }.map { [.removeBlock(id: $0.id, title: $0.title, span: $0.span, tasks: $0.tasks)] } ?? []
            case 9, 10:
                // From one to another: the end and the start in the same order.
                if let work = picture.work, let id = work.block, let block, block.id != id, !block.finished, dice.chance(25) { return [.finishWork(block: id, title: work.title, since: work.since, at: now)] + begin(block) }
                if let work = picture.work, let id = work.block { return work.running && dice.chance(40) ? [.pauseWork(block: id, title: work.title, since: work.since, at: now)] : work.running || dice.chance(50) ? [.finishWork(block: id, title: work.title, since: work.since, at: now)] : [.startWork(block: id, at: now)] }
                return block.map(begin) ?? []
            default: return [.addReminder(SyncReminder(id: id, title: "Cumple \(serial)", due: SyncDue(day: "2027-01-0\(1 + dice.roll(9))"), yearly: true))]
            }
        }
        guard !calm, dice.chance(25) else { return (one(), []) }
        // A batch over different things, decided on the day as it was read.
        var ops: [SyncOp] = [], touched = Set<String>()
        for item in picture.tasks.filter({ !$0.done }).shuffled(using: &dice).prefix(3) where touched.insert(item.id).inserted { ops.append(.setDue(task: item.id, from: item.due, to: due())) }
        if let block { ops.append(.changeBlock(id: block.id, from: block.span, to: placed(block, hours(), picture))) }
        for n in 0..<2 { ops.append(.createBlock(id: id + "c\(n)", title: "Lote \(serial)", span: hours(), tasks: [])) }
        return (ops, [picture.reading(of: now, calendar: world.calendar)])
    }
    func step() async throws {
        // Now and then hours go by: the phone in a drawer, the night.
        clock.addTimeInterval(TimeInterval(dice.chance(4) ? 3600 * (1 + dice.roll(9)) : dice.roll(300))); world.clock = clock
        if dice.chance(1) { world.calendar.timeZone = TimeZone(identifier: Self.zones[dice.roll(Self.zones.count)])!; stats["viajes", default: 0] += 1 }
        let index = dice.roll(clients.count), client = clients[index]
        switch dice.roll(10) {
        case 0...3:
            if dice.chance(20), let notice = client.phone.notices.randomElement(using: &dice), let old = notice.order {
                if let again = try? client.phone.retry(notice.id) { client.orders.append(again); retried[old.id] = again.id; stats["insistir", default: 0] += 1 }
                if client.disk.dead { try restart(client, index); if let last = client.phone.pending.last, !client.orders.contains(where: { $0.id == last.id }) { retried[old.id] = last.id }; adopt(client) }
            } else if dice.chance(15), let last = client.orders.last, onScreen(last, client) {
                if let undo = try? client.phone.undo(last.id) { client.orders.append(undo); stats["deshacer", default: 0] += 1; trace("\(index) deshace \(undo.ops)") }
                if client.disk.dead { try restart(client, index); adopt(client) }
            } else {
                let (ops, reading) = gesture(client)
                if !ops.isEmpty {
                    let before = client.phone.picture
                    if let order = try? client.phone.perform(ops, reading: reading) { client.orders.append(order); trace("\(index) \(ops)"); stats[ops.count > 1 ? "lotes" : "órdenes", default: 0] += 1 }
                    else if !client.disk.dead { try need(client.phone.picture == before, "a gesture not saved must not show") }
                    // Written, and the app died before saying so: it is there after opening it again.
                    if client.disk.dead { try restart(client, index); adopt(client) }
                }
            }
        case 4, 5: await client.phone.sync(); trace("\(index) sincroniza, foto \(client.phone.photoAt?.formatted(.iso8601) ?? "-") sesión \(client.phone.picture.work?.block ?? "-") por enviar \(client.phone.pending.flatMap(\.ops).map { "\($0)".prefix(24) })\(client.disk.dead ? " y muere" : "")"); if client.disk.dead { try restart(client, index) }
        case 6, 7: await desk.sync(); trace("Mac, sesión \(world.open?.block ?? "-") en espera \(desk.waiting)"); if deskDisk.dead || world.dead { try restartDesk() }
        case 8:
            if dice.chance(20) { try restart(client, index) } else if dice.chance(20) { kill(); try restartDesk() } else if dice.chance(20) { shelves[index].expireToken = true }
        default:
            guard !calm else { return }
            // Ángel, on the Mac.
            serial += 1
            switch dice.roll(8) {
            case 5: if let id = world.tasks.keys.sorted().randomElement(using: &dice) { world.tasks[id]?.title = "Mac \(serial)"; world.texts[id, default: []].insert("Mac \(serial)") }
            case 6: if let id = world.blocks.keys.sorted().randomElement(using: &dice) { world.blocks[id]?.title = "Mac \(serial)"; world.texts[id, default: []].insert("Mac \(serial)") }
            case 0: world.tasks["m\(serial)"] = SyncTask(id: "m\(serial)", title: "Mac \(serial)")
            case 1: if let id = world.tasks.keys.sorted().randomElement(using: &dice) { world.tasks[id]?.due = due() }
            case 2: if let id = world.blocks.keys.sorted().randomElement(using: &dice) { world.blocks[id]?.span = hours() }
            case 3: if let id = world.tasks.keys.sorted().randomElement(using: &dice) { world.make(SyncStep(op: .completeTask(id: id, done: true), id: "mac", undoes: nil, ended: false)) }
            case 4: if let id = world.tasks.keys.sorted().randomElement(using: &dice) { world.make(SyncStep(op: .deleteTask(id: id, title: "", due: nil), id: "mac", undoes: nil, ended: false)) }
            default: world.unready = world.unready == nil ? "Conectando" : nil
            }
        }
    }
    func settle() async throws {
        rough = false; world.unready = nil
        if deskDisk.dead || world.dead { try restartDesk() }
        for (index, client) in clients.enumerated() where client.disk.dead { try restart(client, index) }
        for _ in 0..<6 { for client in clients { await client.phone.sync() }; await desk.sync() }
        for client in clients { await client.phone.sync() }
    }
    func verify(expecting: SyncPicture?) throws {
        let truth = world.picture()
        for (index, client) in clients.enumerated() {
            try need(client.phone.pending.isEmpty, "nothing left pending: \(client.phone.pending)")
            try need(client.phone.picture == truth, "client \(index) shows what the Mac has:\n\(client.phone.picture)\n\(truth)")
            try need(shelves[index].parcels.isEmpty, "the shelf is empty")
            let notices = Dictionary(client.phone.notices.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), undone = Set(client.orders.compactMap(\.undoes))
            // Blocks asked for more than once: removed and brought back.
            var asked = [String: Int](); for op in client.orders.flatMap(\.ops) { if case let .createBlock(id, _, _, _) = op { asked[id, default: 0] += 1 } }
            let again = Set(asked.filter { $0.value > 1 }.keys)
            // Asked again after a refusal: what counts is how that one ended.
            let insisted = Set(client.orders.filter { order in retried[order.id] != nil || retried.values.contains(order.id) }.flatMap(\.ops).flatMap(\.touches))
            for order in client.orders where retried[order.id] == nil {
                let failed = notices[order.id] != nil, half = notices[order.id]?.reason.contains("Una parte") == true
                if half { stats["a medias y dicho", default: 0] += 1 }
                if failed { stats["rechazadas", default: 0] += 1; if notices[order.id]!.conflict { stats["conflictos", default: 0] += 1 } }
                try need(!calm || !failed, "alone, nothing is refused: \(notices[order.id]!.reason) \(order.ops)")
                for op in order.ops {
                    switch op {
                    case let .createTask(id, title, _, _) where order.undoes == nil:
                        if failed { try need(world.tasks[id] == nil || half || undone.contains(order.id) || insisted.contains(id), "refused whole: \(title)"); try need(notices[order.id]?.order?.ops == order.ops, "its text is still in the notice") }
                        else if !undone.contains(order.id) { try need(world.tasks[id] != nil || world.deleted.contains(id), "lost: \(title)") }
                    case let .createBlock(id, title, _, _) where order.undoes == nil && failed && !half && !again.contains(id) && !insisted.contains(id): try need(world.blocks[id] == nil, "refused whole: \(title) · \(notices[order.id]?.reason ?? "") · \(world.performed.filter { $0.key.hasPrefix(order.id) }.map { "\($0.key.dropFirst(36))×\($0.value)" }.sorted()) · \(order.ops)")
                    case let .addReminder(reminder) where !failed && !undone.contains(order.id) && order.undoes == nil: try need(world.reminders[reminder.id] != nil || world.removed.contains(reminder.id), "lost: \(reminder.title)")
                    case let .createBlock(id, title, _, _) where !failed && !undone.contains(order.id) && order.undoes == nil: try need(world.blocks[id] != nil || world.removed.contains(id), "lost: \(title)")
                    case let .setTitle(id, _, title) where order.undoes == nil:
                        try need(failed ? notices[order.id]?.order?.ops == order.ops : world.texts[id]?.contains(title) ?? false || world.deleted.contains(id) || undone.contains(order.id), "a new name is there or in a notice: \(title)")
                    case let .editBlock(id, _, from, to) where order.undoes == nil && from.title != to.title:
                        try need(failed ? notices[order.id]?.order?.ops == order.ops : world.texts[id]?.contains(to.title) ?? false || undone.contains(order.id), "a block's new name is there or in a notice: \(to.title)")
                    case let .finishWork(id, _, since?, at) where !failed && at > since:
                        let step = order.id + "/0"
                        try need(world.stretches[id]?[step] == DateInterval(start: since, end: at), "worked time kept once")
                    default: break
                    }
                }
            }
        }
        try need(world.trampled.isEmpty, "written over something nobody had seen: \(world.trampled)")
        try need(world.dragged.isEmpty, "a block under way keeps its beginning: \(world.dragged)")
        for (id, times) in world.created { try need(times == 1, "\(id) created \(times) times") }
        if let expecting {
            let show = clients[0].phone.picture
            // Reopened the day after: the phone no longer had it whole, so it comes with the next photo.
            let back = Set(clients[0].orders.flatMap(\.ops).compactMap { op in if case let .completeTask(id, false) = op { id } else { nil } })
            func open(_ picture: SyncPicture) -> [String] { picture.tasks.filter { !$0.done && !back.contains($0.id) }.map { "\($0.id) \($0.title) \($0.priority) \(String(describing: $0.due))" }.sorted() }
            // Drawn before midnight, the phone still shows the day that is over.
            let days = SyncSpan(start: max(show.days.start, expecting.days.start), end: min(show.days.end, expecting.days.end))
            func grid(_ picture: SyncPicture) -> [String] { picture.blocks.filter { $0.span.end > days.start && $0.span.start < days.end }.map { "\($0.id) \($0.span) \($0.title) \($0.tasks) \($0.finished) \($0.worked)" }.sorted() }
            try need(open(expecting) == open(show), "the list ended as the phone drew it:\n\(open(expecting))\n\(open(show))")
            try need(grid(expecting) == grid(show), "the day ended as the phone drew it:\n\(grid(expecting))\n\(grid(show))")
            try need(expecting.work?.block == show.work?.block && expecting.work?.running == show.work?.running, "the session too")
        }
    }
}

struct StoryReport: Codable { var failures: [String] = [], stats: [String: Int] = [:] }

@MainActor func tell(calm: Bool, seeds: Range<Int>) async -> StoryReport {
    var report = StoryReport()
    for seed in seeds { advanced("historia \(seed)")
        do {
            let story = try Story(seed, calm: calm)
            do {
                for _ in 0..<70 { try await story.step() }
                let phone = story.clients[0].phone, drawn = calm && phone.photoAt != nil ? phone.picture : nil
                try await story.settle(); try story.verify(expecting: drawn)
            } catch { report.failures.append("seed \(seed): \((error as NSError).domain.prefix(1500))") }
            report.stats.merge(story.stats, uniquingKeysWith: +)
        } catch { report.failures.append("seed \(seed): \(error)") }
        if report.failures.count >= 2 { break }
    }
    return report
}

/// The seeds, shared among a few processes of this same program.
@MainActor func storyChecks(_ checks: Checks, seeds: Int) async throws {
    let share = 4, size = (seeds + share - 1) / share
    for calm in [true, false] {
        let children = try (0..<share).map { n -> (Process, Pipe) in
            let child = Process(), pipe = Pipe()
            child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]); child.standardOutput = pipe
            child.arguments = ["--stories", calm ? "calm" : "both", "\(n * size)", "\(min(seeds, (n + 1) * size))"]
            try child.run(); return (child, pipe)
        }
        var total = StoryReport()
        waitingForOthers()
        for (child, pipe) in children {
            let data = pipe.fileHandleForReading.readDataToEndOfFile(); child.waitUntilExit()
            let part = (try? JSONDecoder().decode(StoryReport.self, from: data)) ?? StoryReport(failures: ["a share of the stories crashed (\(child.terminationStatus))"])
            total.failures += part.failures; total.stats.merge(part.stats, uniquingKeysWith: +)
        }
        if !total.failures.isEmpty { fputs(total.failures.joined(separator: "\n") + "\n", stderr) }
        let stats = total.stats
        print(calm ? "calm" : "both", stats.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: " · "))
        try checks.check(calm ? "\(seeds) stories of the phone alone with failing network, disk and processes: it ends as the phone drew it"
                              : "\(seeds) stories of phone, Claude and Mac editing at once: nothing lost, nothing twice, all alike", total.failures.isEmpty)
        try checks.check(calm ? "those stories did have deaths and undos" : "those stories did have refusals, conflicts and batches",
            calm ? stats["muertes del Mac"] ?? 0 > seeds && stats["deshacer"] ?? 0 > seeds / 2 : ["rechazadas", "conflictos", "lotes"].allSatisfy { stats[$0] ?? 0 > seeds })
    }
}

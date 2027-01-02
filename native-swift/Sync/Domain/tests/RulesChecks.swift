import Foundation
@testable import SyncDomain

@MainActor private struct Pair {
    let world = World(), shelf = MemorySyncTransport(), disk = Disk(), phone: SyncClient, desk: SyncDesk
    init() throws {
        world.tasks["a"] = SyncTask(id: "a", title: "Pagar", due: SyncDue(day: "2026-12-24")); world.tasks["b"] = SyncTask(id: "b", title: "Leer")
        world.blocks["x"] = SyncBlock(id: "x", title: "Danza", span: span(10, 11), tasks: [SyncBlockTask(id: "b", title: "Leer")])
        world.blocks["y"] = SyncBlock(id: "y", title: "Zoo", span: span(12, 13))
        phone = try SyncClient(transport: shelf, queue: Disk(), photo: Disk(), now: { at(9) })
        desk = try SyncDesk(transports: ["icloud": shelf], store: disk, host: world, now: { at(9) })
    }
    func round() async { await phone.sync(); await desk.sync(); await phone.sync(); await desk.sync() }
}

@MainActor func rulesChecks(_ checks: Checks) async throws {
    // The Mac off.
    var p = try Pair(); await p.desk.sync(); await p.phone.sync()
    let order = try p.phone.perform([.createTask(id: "n", title: "Llamar a Marta", due: nil)])
    await p.phone.sync(); await p.phone.sync()
    try checks.check("shown at once and kept while the Mac is off", p.phone.picture.tasks.contains { $0.id == "n" } && p.phone.pending.count == 1 && p.phone.outcome(of: order.id) == nil)
    await p.desk.sync(); await p.phone.sync()
    try checks.check("answered when the Mac comes back", p.world.tasks["n"]?.title == "Llamar a Marta" && p.phone.pending.isEmpty && p.phone.outcome(of: order.id) == .done)
    try p.phone.undo(order.id); await p.round()
    try checks.check("undo after the answer", p.world.tasks["n"] == nil && p.phone.picture == p.world.picture())

    // Nobody's: taken from the phone, given back, and one that somebody else took first.
    p = try Pair(); p.world.free["f"] = SyncTask(id: "f", title: "Libre", origin: "notion"); await p.desk.sync(); await p.phone.sync()
    let claim = try p.phone.perform([.claimTask(id: "f", title: "Libre", backlog: false, taken: true)])
    try checks.check("taken on the phone it is his at once", p.phone.picture.tasks.contains { $0.id == "f" } && p.phone.picture.free?.isEmpty != false)
    await p.round()
    try checks.check("and on the Mac", p.world.tasks["f"] != nil && p.world.free["f"] == nil && p.phone.outcome(of: claim.id) == .done)
    try p.phone.undo(claim.id); await p.round()
    try checks.check("given back, it is nobody's and not deleted", p.world.free["f"] != nil && p.world.tasks["f"] == nil && !p.world.deleted.contains("f") && p.phone.picture.free?.map(\.id) == ["f"])
    p.world.free["f"] = nil; let lateClaim = try p.phone.perform([.claimTask(id: "f", title: "Libre", backlog: false, taken: true)]); await p.round()
    try checks.check("somebody else took it first: refused with why, and not in his list", p.phone.outcome(of: lateClaim.id) == .conflict("Ya la tiene otra persona") && !p.phone.picture.tasks.contains { $0.id == "f" })

    // Where a task stands: moved on the phone, taken back, and put aside on the Mac meanwhile.
    p = try Pair(); p.world.tasks["a"]?.bucket = "next"; await p.desk.sync(); await p.phone.sync()
    let placed = try p.phone.perform([.placeTask(id: "a", title: "A", from: "next", to: "doing")])
    try checks.check("moved on the phone it is there at once", p.phone.picture.tasks.first { $0.id == "a" }?.bucket == "doing")
    await p.round(); let moved = p.world.tasks["a"]?.bucket
    try p.phone.undo(placed.id); await p.round()
    try checks.check("and on the Mac, and back", moved == "doing" && p.world.tasks["a"]?.bucket == "next" && p.phone.outcome(of: placed.id) == .done)
    p.world.tasks["a"]?.bucket = "doing"; try p.phone.perform([.placeTask(id: "a", title: "A", from: "next", to: "someday")]); await p.round()
    try checks.check("work moves a task by itself: that is no disagreement", p.world.tasks["a"]?.bucket == "someday" && p.phone.notices.isEmpty)
    p.world.tasks["a"]?.bucket = "waiting"; try p.phone.perform([.placeTask(id: "a", title: "A", from: "someday", to: "doing")]); await p.round()
    try checks.check("put in «Esperando» on the Mac, it stays and the phone is told", p.world.tasks["a"]?.bucket == "waiting" && p.phone.notices.first?.reason == "En el Mac está en «Esperando»")
    try p.phone.retry(p.phone.notices[0].id); await p.round()
    try checks.check("insisting moves it", p.world.tasks["a"]?.bucket == "doing" && p.phone.notices.isEmpty)

    // A plan: what each one changed of it stays, whoever came first.
    func inside(_ ids: String...) -> [SyncBlockTask] { ids.map { SyncBlockTask(id: $0, title: $0) } }
    let trip = SyncReminder(id: "event:m", title: "Bilbao", due: SyncDue(day: "2027-01-07"), tasks: inside("a", "b"))
    var longer = trip; longer.until = "2027-01-08"; longer.tasks = inside("b", "c")
    var there = trip; there.title = "Bilbao con Luis"; there.tasks = inside("a", "b", "z")
    let joined = longer.merged(into: there, from: trip)
    try checks.check("a plan changed on both keeps what each one did", joined.title == "Bilbao con Luis" && joined.until == "2027-01-08" && joined.tasks?.map(\.id) == ["b", "z", "c"])
    var drawn = SyncPicture(days: SyncSpan(start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 1)), tasks: [SyncTask(id: "a", title: "A")])
    drawn.apply(.setPlan(from: nil, to: trip), at: Date()); drawn.apply(.completeTask(id: "a", done: true), at: Date()); drawn.apply(.setPlan(from: trip, to: longer), at: Date())
    try checks.check("and it is drawn at once", drawn.reminders.first?.until == "2027-01-08" && drawn.reminders.first?.tasks?.map(\.id) == ["b", "c"] && SyncOp.setPlan(from: nil, to: trip).inverse(at: Date()) == .setPlan(from: trip, to: nil))

    // Both change the same.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    p.world.tasks["a"]?.due = SyncDue(day: "2026-12-28")
    try p.phone.perform([.setDue(task: "a", from: SyncDue(day: "2026-12-24"), to: SyncDue(day: "2026-12-25"))]); await p.round()
    try checks.check("the Mac's date stays and the phone is told", p.world.tasks["a"]?.due?.day == "2026-12-28" && p.phone.notices.first?.conflict == true
        && p.phone.notices.first?.reason == "En el Mac está para el 28 de diciembre")
    try p.phone.retry(p.phone.notices[0].id); await p.round()
    try checks.check("insisting puts the phone's", p.world.tasks["a"]?.due?.day == "2026-12-25" && p.phone.notices.isEmpty)
    p.world.tasks["b"]?.done = true
    try p.phone.perform([.completeTask(id: "b", done: true)]); await p.round()
    try checks.check("done on both is no conflict", p.phone.notices.isEmpty)

    // Moved by the Mac on its own, with nobody deciding it, what the phone asked over the old hour is no conflict; moved by Ángel, it is.
    for alone in [true, false] {
        p = try Pair(); await p.desk.sync(); await p.phone.sync()
        p.world.blocks["x"]?.span = span(11, 12); p.world.blocks["y"]?.span = span(13, 14); if alone { p.world.asides = ["x": span(10, 11), "y": span(12, 13)] }
        let moves = try p.phone.perform([.changeBlock(id: "x", from: span(10, 11), to: span(15, 16))]), leaves = try p.phone.perform([.removeBlock(id: "y", title: "Zoo", span: span(12, 13), tasks: [])]); await p.round()
        try checks.check(alone ? "a block the Mac moved by itself goes where the phone says" : "one moved on purpose stays, and it is said", alone
            ? p.world.blocks["x"]?.span == span(15, 16) && p.world.blocks["y"] == nil && p.phone.notices.isEmpty
            : p.phone.outcome(of: moves.id) == .conflict("En el Mac está a otra hora") && p.phone.outcome(of: leaves.id) == .conflict("En el Mac está a otra hora") && p.world.blocks["x"]?.span == span(11, 12))
    }

    // Deleted, brought back and deleted again, with the origin slow to bring it back: the last one stands, and is not taken for the undo of the one before.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    let took = SyncOp.deleteTask(id: "a", title: "Pagar", due: SyncDue(day: "2026-12-24"))
    try p.phone.perform([took]); await p.round(); p.world.refuses = { op in if case .createTask = op { .later("Todoist no responde") } else { nil } }
    try p.phone.perform([.createTask(id: "a", title: "Pagar", due: SyncDue(day: "2026-12-24"))]); await p.round()
    let final = try p.phone.perform([took]); await p.round(); p.world.refuses = { _ in nil }; await p.round(); await p.round()
    try checks.check("deleted, brought back and deleted again with the origin slow: it is deleted, by the last one", p.world.tasks["a"] == nil && p.world.performed[final.id + "/0"] == 1 && p.phone.pending.isEmpty && p.phone.notices.isEmpty)

    // Editing what the Mac changed meanwhile.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    p.world.tasks["a"]?.title = "Pagar el agua"; p.world.blocks["x"]?.tasks.append(SyncBlockTask(id: "a", title: "Pagar"))
    try p.phone.perform([.setTitle(task: "a", from: "Pagar", to: "Pagar la luz")])
    try p.phone.perform([.editBlock(id: "x", at: at(10), from: SyncBlockText(title: "Danza", tasks: [SyncBlockTask(id: "b", title: "Leer")]), to: SyncBlockText(title: "Estudiar", tasks: []))]); await p.round()
    try checks.check("another name given on the Mac stays, and the phone is told", p.world.tasks["a"]?.title == "Pagar el agua" && p.phone.notices.map(\.reason) == ["En el Mac se llama «Pagar el agua»"])
    try checks.check("a task put in the block on the Mac stays when the phone takes another out", p.world.blocks["x"]?.title == "Estudiar" && p.world.blocks["x"]?.tasks.map(\.id) == ["a"])
    try p.phone.retry(p.phone.notices[0].id); await p.round()
    try checks.check("insisting puts the phone's name", p.world.tasks["a"]?.title == "Pagar la luz" && p.phone.notices.isEmpty)
    // A change of its tasks alone, refused; the block gets another name, and then he insists.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    p.world.refuses = { op in if case .editBlock = op { .refused("Google no lo aceptó") } else { nil } }
    try p.phone.perform([.editBlock(id: "x", at: at(10), from: SyncBlockText(title: "Danza", tasks: []), to: SyncBlockText(title: "Danza", tasks: [SyncBlockTask(id: "a", title: "Pagar")]))]); await p.round()
    p.world.refuses = { _ in nil }
    try p.phone.perform([.editBlock(id: "x", at: at(10), from: SyncBlockText(title: "Danza", tasks: []), to: SyncBlockText(title: "Estudiar", tasks: []))]); await p.round()
    try p.phone.retry(p.phone.notices[0].id); await p.round()
    try checks.check("insisting on its tasks leaves the name it was given since", p.world.blocks["x"]?.title == "Estudiar" && p.world.blocks["x"]?.tasks.contains { $0.id == "a" } == true && p.phone.notices.isEmpty)
    // «A la lista» with something else that is refused; then the block cannot come back, nor the task go.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    p.world.refuses = { op in switch op { case .setTitle, .createBlock: .refused("Google no lo aceptó"); default: nil } }
    let became = try p.phone.perform([.createTask(id: "t-x", title: "Danza", due: nil), .removeBlock(id: "x", title: "Danza", span: span(10, 11), tasks: []), .setTitle(task: "a", from: "Pagar", to: "Pagar la luz")]); await p.round()
    try checks.check("a block that cannot come back stays as the task it turned into, and it is said", p.world.blocks["x"] == nil && p.world.tasks["t-x"]?.title == "Danza"
        && p.phone.outcome(of: became.id) == .refused("Google no lo aceptó. Una parte ya estaba hecha y no se pudo deshacer"))
    // The same, and Google says it later, as it does: seen as back until then.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    p.world.refuses = { op in if case .setTitle = op { .refused("Google no lo aceptó") } else { nil } }
    p.world.ends = { [world = p.world] _ in guard world.blocks["x"] != nil else { return .done }; world.blocks["x"] = nil; return .refused("Google rechazó el cambio") }
    let saidLater = try p.phone.perform([.createTask(id: "t-x", title: "Danza", due: nil), .removeBlock(id: "x", title: "Danza", span: span(10, 11), tasks: []), .setTitle(task: "a", from: "Pagar", to: "Pagar la luz")]); await p.round()
    try checks.check("…also when Google says so later", p.world.blocks["x"] == nil && p.world.tasks["t-x"]?.title == "Danza" && p.phone.outcome(of: saidLater.id) == .refused("Google no lo aceptó. Una parte ya estaba hecha y no se pudo deshacer"))
    // And it does come back when Google lets it: the task it turned into goes.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    p.world.refuses = { op in if case .setTitle = op { .refused("Google no lo aceptó") } else { nil } }
    let cameBack = try p.phone.perform([.createTask(id: "t-x", title: "Danza", due: nil), .removeBlock(id: "x", title: "Danza", span: span(10, 11), tasks: []), .setTitle(task: "a", from: "Pagar", to: "Pagar la luz")]); await p.round()
    try checks.check("…and once back it is not in both places", p.world.blocks["x"]?.title == "Danza" && p.world.tasks["t-x"] == nil && p.phone.outcome(of: cameBack.id) == .refused("Google no lo aceptó"))
    // «Deshacer» of «A la lista»: the block is made again and its task deleted; Google then does not take the block.
    p = try Pair(); p.world.tasks["t-z"] = SyncTask(id: "t-z", title: "Danza", due: SyncDue(day: "2026-12-21")); await p.desk.sync(); await p.phone.sync()
    p.world.ends = { [world = p.world] _ in guard world.blocks["z"] != nil else { return .done }; world.blocks["z"] = nil; return .refused("Google rechazó el cambio") }
    let backAgain = try p.phone.perform([.createBlock(id: "z", title: "Danza", span: span(15, 16), tasks: []), .deleteTask(id: "t-z", title: "Danza", due: SyncDue(day: "2026-12-21"))]); await p.round()
    try checks.check("a task turned back into a block that Google does not take is there again", p.world.blocks["z"] == nil && p.world.tasks["t-z"]?.title == "Danza" && p.world.tasks["t-z"]?.due?.day == "2026-12-21"
        && p.phone.outcome(of: backAgain.id) == .refused("Google rechazó el cambio"))
    // From one block to another; Google refuses the second long after, or at once.
    for late in [true, false] {
        p = try Pair(); await p.desk.sync(); await p.phone.sync(); p.world.open = SyncWork(block: "x", title: "Redes", since: at(8), target: 3600)
        let end = late ? at(8.5) : at(8.99)
        let passed = try p.phone.perform([.finishWork(block: "x", title: "Redes", since: at(8), at: end), .changeBlock(id: "y", from: span(12, 13), to: span(9, 10)), .startWork(block: "y", at: at(9))]); await p.round()
        let went = p.phone.outcome(of: passed.id) == .done; p.world.open = nil
        try p.desk.refuse(passed.id, reason: "Google rechazó el cambio"); await p.round()
        try checks.check(late ? "refused late, what had ended does not begin to count again by itself" : "refused at once, it goes on as if it had not stopped", went && p.world.blocks["y"]?.span == span(12, 13)
            && (late ? p.world.open == nil : p.world.open?.block == "x"))
    }
    // One of its changes was already so when it came; refused later, that one is not taken back.
    p = try Pair(); await p.desk.sync(); await p.phone.sync(); p.world.tasks["a"] = nil
    let partly = try p.phone.perform([.deleteTask(id: "a", title: "Pagar", due: SyncDue(day: "2026-12-24")), .changeBlock(id: "x", from: span(10, 11), to: span(12, 13)), .setTitle(task: "b", from: "Leer", to: "Leer más")]); await p.round()
    let taken = p.phone.outcome(of: partly.id) == .done; try p.desk.refuse(partly.id, reason: "Google rechazó el cambio"); await p.round()
    try checks.check("refused later, it takes back what it made and not what it found done", taken && p.world.tasks["a"] == nil && p.world.blocks["x"]?.span == span(10, 11) && p.world.tasks["b"]?.title == "Leer")

    // «En 15 min» pressed on the phone when its block has just begun on the Mac.
    for (name, since) in [("under way", at(10)), ("paused", nil)] as [(String, Date?)] {
        p = try Pair(); await p.desk.sync(); await p.phone.sync()
        p.world.open = SyncWork(block: "x", title: "Danza", since: since, target: 3600)
        let late = try p.phone.perform([.changeBlock(id: "x", from: span(10, 11), to: span(10.25, 11.25))], title: "Danza"); await p.round()
        try checks.check("a block \(name) on the Mac is not moved from afar: hours and timer stay, and it is said", p.phone.outcome(of: late.id) == .refused("Ya está empezado, así que sigue a su hora")
            && p.world.blocks["x"]?.span == span(10, 11) && p.world.open?.target == 3600 && p.phone.picture == p.world.picture() && p.phone.picture.work?.block == "x")
        try p.phone.dismiss(late.id)
        let more = try p.phone.perform([.changeBlock(id: "x", from: span(10, 11), to: span(10, 11.25))]); await p.round()
        try checks.check("…a quarter more, \(name), is", p.phone.outcome(of: more.id) == .done && p.world.blocks["x"]?.span == span(10, 11.25) && p.world.open?.target == 4500)
    }
    p.world.open = SyncWork(block: "x", title: "Danza", since: at(10), target: 3600)
    let twin = try p.phone.perform([.changeBlock(id: "x", from: span(10, 11.25), to: span(10.1, 11.35)), .startWork(block: "x", at: at(10.1))]); await p.round()
    try checks.check("begun on both, it goes on as the Mac has it and nothing is refused", p.phone.outcome(of: twin.id) == .done && p.world.blocks["x"]?.span == span(10, 11.25) && p.world.open?.since == at(10) && p.phone.picture == p.world.picture())
    // Begun and ended on the phone meanwhile: its hours count all the same.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    p.world.open = SyncWork(block: "x", title: "Danza", since: at(10), target: 3600)
    let apart = try p.phone.perform([.changeBlock(id: "x", from: span(10, 11), to: span(10.05, 11.05)), .startWork(block: "x", at: at(10.05)), .finishWork(block: "x", title: "Danza", since: at(10.05), at: at(10.55))]); await p.round()
    try checks.check("begun on both and ended on the phone, it ends with those hours and at its own hour", p.phone.outcome(of: apart.id) == .done && p.world.open == nil && p.world.blocks["x"]?.span == span(10, 11) && p.world.blocks["x"]?.worked == 1800)
    // From one to another, when the Mac had already passed to it: what the order ends is the other, so this one is as begun as before.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    p.world.open = SyncWork(block: "x", title: "Danza", since: at(10), target: 3600)
    let next = try p.phone.perform([.finishWork(block: "y", title: "Trabajo de Arte", since: at(9.5), at: at(10.05)), .changeBlock(id: "x", from: span(10, 11), to: span(10.05, 11.05)), .startWork(block: "x", at: at(10.05))]); await p.round()
    try checks.check("passing to a block the Mac had already begun leaves it at its hour, and what was worked in the other is kept", p.phone.outcome(of: next.id) == .done && p.world.blocks["x"]?.span == span(10, 11)
        && p.world.open?.since == at(10) && p.world.open?.target == 3600 && p.world.blocks["y"]?.worked == 1980)
    // Nor does anybody make room for it, also past a meeting.
    p.world.blocks["y"] = SyncBlock(id: "y", title: "Trabajo de Arte", span: span(11, 12)); p.world.blocks["m"] = SyncBlock(id: "m", title: "Daily", span: span(12, 12.5), own: false); p.world.blocks["v"] = SyncBlock(id: "v", title: "Correos", span: span(13, 14))
    await p.round()
    let crowd = try p.phone.perform([.changeBlock(id: "x", from: span(10, 11), to: span(10.25, 11.25)), .changeBlock(id: "y", from: span(11, 12), to: span(12.5, 13.5)), .changeBlock(id: "v", from: span(13, 14), to: span(13.5, 14.5)),
        .startWork(block: "x", at: at(10.25))]); await p.round()
    try checks.check("begun on both, nobody makes room for it, also past a meeting", p.phone.outcome(of: crowd.id) == .done && ["x", "y", "v"].map { p.world.blocks[$0]?.span } == [span(10, 11), span(11, 12), span(13, 14)]
        && p.phone.picture == p.world.picture())
    // Several gestures in one order, from a while without sending: what he moved himself is moved, and all the rest with it, never two at once.
    p.world.blocks["w"] = SyncBlock(id: "w", title: "Fotos", span: span(15, 16)); await p.round()
    let several = try p.phone.perform([.changeBlock(id: "v", from: span(13, 14), to: span(37, 38)), .changeBlock(id: "w", from: span(15, 16), to: span(9, 10)), .changeBlock(id: "x", from: span(10, 11), to: span(10.25, 11.25)),
        .changeBlock(id: "y", from: span(11, 12), to: span(11.25, 12.25)), .startWork(block: "x", at: at(10.25))]); await p.round()
    try checks.check("begun on both, a block he took to tomorrow or to an earlier hour in the same order goes there", p.phone.outcome(of: several.id) == .done
        && ["x", "y", "v", "w"].map { p.world.blocks[$0]?.span } == [span(10, 11), span(11.25, 12.25), span(37, 38), span(9, 10)] && p.phone.picture == p.world.picture())
    p.world.blocks["y"]?.span = span(11, 12); p.world.blocks["v"]?.span = span(37, 38); p.world.blocks["w"]?.span = span(15, 16); await p.round()
    let between = try p.phone.perform([.changeBlock(id: "w", from: span(15, 16), to: span(11.25, 12.25)), .changeBlock(id: "y", from: span(11, 12), to: span(12.25, 13.25)), .changeBlock(id: "x", from: span(10, 11), to: span(10.25, 11.25)),
        .startWork(block: "x", at: at(10.25))]); await p.round()
    try checks.check("…and one he put between them does not end over the one it pushed", p.phone.outcome(of: between.id) == .done
        && ["x", "w", "y"].map { p.world.blocks[$0]?.span } == [span(10, 11), span(11.25, 12.25), span(12.25, 13.25)] && p.phone.picture == p.world.picture())
    p.world.blocks["w"] = nil; p.world.blocks["y"]?.span = span(11, 12); p.world.blocks["v"]?.span = span(13, 14)
    p.world.blocks["x"]?.span = span(10, 11.25); await p.round()
    // Paused and gone on with, on the phone: the same start of a session, but its block is where it was and makes room for the rest it took.
    p.world.open = SyncWork(block: "x", title: "Danza", since: nil, done: 1800, target: 3600)
    let onwards = try p.phone.perform([.changeBlock(id: "y", from: span(11, 12), to: span(11.25, 12.25)), .startWork(block: "x", at: at(10.75))]); await p.round()
    try checks.check("gone on with after a pause, what comes behind makes room", p.phone.outcome(of: onwards.id) == .done && p.world.blocks["y"]?.span == span(11.25, 12.25) && p.world.open?.since == at(10.75))
    try p.phone.perform([.pauseWork(block: "x", title: "Danza", since: at(10.75), at: at(10.8))]); await p.round()
    let unpaused = try p.phone.perform([.changeBlock(id: "y", from: span(11.25, 12.25), to: span(11, 12)), .startWork(block: "x", at: at(10.9))]); await p.round()
    try checks.check("a pause taken back puts back what it had moved", p.phone.outcome(of: unpaused.id) == .done && p.world.blocks["y"]?.span == span(11, 12) && p.world.open?.since == at(10.9))
    try p.phone.perform([.pauseWork(block: "x", title: "Danza", since: at(10.9), at: at(11))]); await p.round()
    let short = try p.phone.perform([.changeBlock(id: "x", from: span(10, 11.25), to: span(10, 11.1)), .startWork(block: "x", at: at(11.05))]); await p.round()
    try checks.check("gone on with before a meeting, it ends sooner", p.phone.outcome(of: short.id) == .done && p.world.blocks["x"]?.span == span(10, 11.1) && p.world.open?.since == at(11.05))
    p.world.blocks["x"]?.span = span(10, 11.25); await p.round()
    let freed = try p.phone.perform([.finishWork(block: "x", title: "Danza", since: at(10), at: at(10.5)), .changeBlock(id: "x", from: span(10, 11.25), to: span(12, 13.25))]); await p.round()
    try checks.check("one ended in the same order can be moved", p.phone.outcome(of: freed.id) == .done && p.world.open == nil && p.world.blocks["x"]?.span == span(12, 13.25))

    // Batches.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    var read = p.phone.picture.reading(span(0, 24), day: "2026-12-21")
    let batch: [SyncOp] = [.changeBlock(id: "x", from: span(10, 11), to: span(15, 16)), .createBlock(id: "z", title: "Gimnasio", span: span(18, 19), tasks: []), .setDue(task: "b", from: nil, to: SyncDue(day: "2026-12-21"))]
    let whole = try p.phone.perform(batch, reading: [read], title: "Organizar"); await p.round()
    try checks.check("a batch goes in whole", p.phone.outcome(of: whole.id) == .done && p.world.blocks["z"] != nil && p.world.blocks["x"]?.span == span(15, 16))
    try p.phone.undo(whole.id); await p.round()
    try checks.check("one undo takes the batch back", p.world.blocks["z"] == nil && p.world.blocks["x"]?.span == span(10, 11) && p.world.tasks["b"]?.due == nil && p.phone.notices.isEmpty)
    read = p.phone.picture.reading(span(0, 24), day: "2026-12-21")
    p.world.blocks["y"]?.title = "Trabajo de Arte"
    let stale = try p.phone.perform(batch, reading: [read]); await p.round()
    try checks.check("refused whole if the day changed, even in something else", p.phone.outcome(of: stale.id) == .conflict("El día ha cambiado desde que se leyó") && p.world.blocks["z"] == nil)
    let before = p.world.picture()
    p.world.refuses = { if case .setDue(_, nil, _) = $0 { .refused("Todoist no lo aceptó") } else { nil } }
    let broken = try p.phone.perform(batch); await p.round()
    try checks.check("refused half-way, what was made goes back", p.phone.outcome(of: broken.id) == .refused("Todoist no lo aceptó") && p.world.picture() == before)
    p.world.refuses = { _ in nil }
    var later = p.phone.picture; later.work = SyncWork(block: "x", title: "Danza", since: at(10), target: 3600); let running = later.reading(span(0, 24), day: "d")
    later.work?.done = 500; later.blocks[0].worked = 500
    try checks.check("time going by is not a change of the day; pausing is", later.reading(span(0, 24), day: "d") == running && { later.work?.since = nil; return later.reading(span(0, 24), day: "d") != running }())

    // Something in the way does not stop the rest.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    p.world.refuses = { if case .completeTask = $0 { .later("Todoist no responde") } else { nil } }
    let held = try p.phone.perform([.completeTask(id: "a", done: true)])
    try p.phone.perform([.setDue(task: "a", from: SyncDue(day: "2026-12-24"), to: nil)]); try p.phone.perform([.createTask(id: "n", title: "Otra", due: nil)]); await p.round()
    try checks.check("an order that waits holds only what touches the same", p.world.tasks["n"] != nil && p.world.tasks["a"]?.due != nil && p.phone.waiting[held.id] == "Todoist no responde" && p.phone.pending.count == 2)
    p.world.refuses = { _ in nil }; await p.round()
    try checks.check("and goes in order when it can", p.world.tasks["a"]?.done == true && p.world.tasks["a"]?.due == nil && p.phone.pending.isEmpty)

    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    p.world.refuses = { if case .finishWork = $0 { .later("Espera") } else { nil } }
    try p.phone.perform([.startWork(block: "x", at: at(8))])
    let finish = try p.phone.perform([.finishWork(block: "x", title: "Danza", since: at(8), at: at(9))]); await p.round()
    try p.phone.undo(finish.id); await p.round(); p.world.refuses = { _ in nil }; await p.round()
    try checks.check("undoing an end that was waiting keeps the hour worked", p.world.blocks["x"]?.worked == 3600 && p.world.open?.block == "x" && p.phone.pending.isEmpty)

    // Versions.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    let device = try p.phone.perform([.createTask(id: "m", title: "Antes", due: nil)]).device; await p.round()
    let future = Data("{\"needs\":2,\"id\":\"f\",\"device\":\"\(device)\",\"number\":2,\"touches\":[\"a\"],\"title\":\"Futuro\",\"at\":1,\"ops\":[{\"paint\":{\"task\":\"a\"}}]}".utf8)
    let unknown = Data("{\"needs\":1,\"id\":\"g\",\"device\":\"\(device)\",\"number\":3,\"touches\":[\"q\"],\"title\":\"Futuro\",\"at\":1,\"ops\":[{\"paint\":{\"task\":\"a\"}}]}".utf8)
    try await p.shelf.send([SyncParcel(id: "f", data: future), SyncParcel(id: "g", data: unknown), SyncParcel(id: "h", data: SyncCoding.encode(SyncOrder(id: "h", device: device, number: 4, at: at(9), ops: [.createTask(id: "k", title: "Después", due: nil)])))])
    await p.desk.sync()
    try checks.check("an order of a newer app waits, said, without stopping the rest", p.desk.waiting == ["f": SyncDesk.updateText, "g": SyncDesk.updateText] && p.world.tasks["k"] != nil)
    let desk2 = try SyncDesk(transports: ["icloud": p.shelf], store: p.disk, host: p.world, now: { at(9) }); await desk2.sync()
    try checks.check("and is still there after restarting", desk2.waiting.count == 2 && desk2.inboxCount == 2)
    try await p.shelf.send([SyncParcel(id: "roto", data: Data("{".utf8))]); await desk2.sync()
    let photo = try SyncCoding.decode(SyncPhoto.self, try await p.shelf.photo()!)
    try checks.check("a damaged order is answered, not ignored", photo.answers.contains { $0.order == "roto" && $0.outcome == .refused("La orden llegó dañada") })
    let shown = p.phone.picture
    var newer = photo; newer.needs = 2; newer.number += 5; newer.picture.tasks = []
    try await p.shelf.publish(SyncCoding.encode(newer)); await p.phone.sync(); _ = try p.phone.perform([.createTask(id: "u", title: "Sigo", due: nil)])
    try checks.check("a photo of a newer Mac keeps the last one and the queue", p.phone.needsUpdate && p.phone.picture.tasks.count == shown.tasks.count + 1 && p.phone.pending.count == 1)
    var extra = try JSONSerialization.jsonObject(with: SyncCoding.encode(photo)) as! [String: Any]; extra["nuevo"] = ["x": 1]; extra["number"] = photo.number + 9
    try await p.shelf.publish(JSONSerialization.data(withJSONObject: extra)); await p.phone.sync()
    try checks.check("a field it does not know is no obstacle", !p.phone.needsUpdate && p.phone.problem == nil)
    let now = p.phone.picture; var old = photo; old.picture.tasks = []; try await p.shelf.publish(SyncCoding.encode(old)); await p.phone.sync()
    try checks.check("an old photo that arrives late changes nothing", p.phone.picture == now && now.tasks.count > 1)

    let oldTask = Data("{\"id\":\"a\",\"title\":\"A\",\"project\":\"\",\"priority\":4,\"done\":false,\"later\":false}".utf8)
    let oldDetail = Data("{\"project\":\"P\"}".utf8)
    try checks.check("photos and orders from before links are still read", try SyncCoding.decode(SyncTask.self, oldTask) == SyncTask(id: "a", title: "A") && SyncCoding.decode(SyncTaskDetail.self, oldDetail) == SyncTaskDetail(project: "P"))
    var linked = SyncPicture(days: span(0, 24)); linked.apply(.createTask(id: "l", title: "Leer", due: nil, detail: SyncTaskDetail(link: "https://a.es/b")), at: at(9))
    try checks.check("a task's link shows on the phone before the Mac answers", linked.tasks.first?.link == "https://a.es/b")

    // Refused late, and unreadable files.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    let block = try p.phone.perform([.createBlock(id: "w", title: "Cena", span: span(20, 21), tasks: [])]); await p.round()
    p.world.blocks["w"] = nil; try p.desk.refuse(block.id, reason: "Google no lo aceptó"); await p.round(); await p.round()
    try checks.check("refused after the answer: said once, with what it was", p.phone.notices.map(\.title) == ["Cena"] && p.phone.notices[0].order?.ops == block.ops)
    try p.phone.dismiss(block.id); await p.round()
    try checks.check("and not said again", p.phone.notices.isEmpty)
    let bad = Disk(); bad.data = Data("x".utf8); let newQueue = Disk(); newQueue.data = Data("{\"version\":9}".utf8)
    try checks.check("a queue or a log that cannot be read is never replaced", (try? SyncClient(transport: p.shelf, queue: bad, photo: Disk())) == nil && (try? SyncDesk(transports: [:], store: bad, host: p.world)) == nil
        && (try? SyncClient(transport: p.shelf, queue: newQueue, photo: Disk())) == nil && bad.data == Data("x".utf8))
    p.phone.onChange = {}
    let wall = try SyncClient(transport: p.shelf, queue: { let d = Disk(); try d.save(SyncCoding.encode(SyncClient.Queue())); d.next = { .fails }; return d }(), photo: Disk())
    try checks.check("not saved, not shown", (try? wall.perform([.createTask(id: "q", title: "X", due: nil)])) == nil && wall.picture.tasks.isEmpty)

    // From the Mac itself, and refusals of a batch that come at the end or later.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    let two: [SyncOp] = [.createTask(id: "s1", title: "Una", due: nil, detail: SyncTaskDetail(project: "P", priority: 1)), .changeBlock(id: "x", from: span(10, 11), to: span(15, 16))]
    let sent = try await p.desk.submit(two, id: "local-1"), repeated = try await p.desk.submit(two, id: "local-1")
    try checks.check("an order of the Mac itself, once however many times it is asked", sent.outcome == .done && repeated.outcome == .done && p.world.performed["local-1/0"] == 1 && p.world.tasks["s1"]?.priority == 1)
    let restarted = try SyncDesk(transports: ["icloud": p.shelf], store: p.disk, host: p.world, now: { at(9) }), after = try await restarted.submit(two, id: "local-1")
    try checks.check("also after restarting", after.outcome == .done && p.world.performed["local-1/0"] == 1)
    var told = [String](); restarted.onLate = { id, why in told.append(id + ": " + why) }
    p.world.blocks["x"]?.span = span(10, 11); try restarted.refuse("local-1", reason: "Google no lo aceptó"); await restarted.sync()
    try checks.check("refused late, the rest of the batch goes back too", p.world.tasks["s1"] == nil && told == ["local-1: Google no lo aceptó"])
    try restarted.refuse("local-1", reason: "Todoist tampoco")
    let unread = try SyncDesk(transports: ["icloud": p.shelf], store: p.disk, host: p.world, now: { at(9) }).unheard
    try checks.check("told once, and kept until Ángel has read it, also after restarting", told.count == 1 && unread?.order == "local-1" && unread?.reason == "Google no lo aceptó")
    restarted.heard("local-1")
    let onceRead = try SyncDesk(transports: ["icloud": p.shelf], store: p.disk, host: p.world, now: { at(9) }).unheard
    try checks.check("read, it is not told again", restarted.unheard == nil && onceRead == nil)
    try restarted.refuse("local-1", reason: "Google", back: true); try restarted.refuse("local-1", reason: "Google", back: true)
    try checks.check("what was to go back and was refused too is told, once", told.count == 2 && told.last?.contains("Una parte") == true && restarted.unheard?.reason.contains("Una parte") == true)
    p.world.ends = { $0 == "local-2" ? .refused("Google no lo aceptó") : .done }
    let ended = try await restarted.submit(two.map { op in if case let .createTask(_, title, due, detail) = op { .createTask(id: "s2", title: title, due: due, detail: detail) } else { op } }, id: "local-2")
    try checks.check("refused at the end, nothing stays", ended.outcome?.reason?.contains("Google no lo aceptó") == true && p.world.tasks["s2"] == nil && p.world.blocks["x"]?.span == span(10, 11))
    p.world.ends = { _ in .done }
    _ = try await restarted.submit([.createTask(id: "s3", title: "Tres", due: nil)], id: "local-3"); p.world.tasks["s3"]?.title = "Tres, con más"
    let undone = try await restarted.submit([.deleteTask(id: "s3", title: "Tres", due: nil)], id: "local-3u", undoes: "local-3")
    try checks.check("undoing does not take away what was changed later", undone.outcome == .conflict("«Tres, con más» ha cambiado después") && p.world.tasks["s3"] != nil)
    // How often, written in its name by the Mac, is not his; anything else he put between brackets is.
    var kept: [String: Bool] = [:]
    for (n, name) in ["Regar (cada lunes)", "Regar (entre semana)", "Regar (terraza)", "Regar (cada lunes) (terraza)"].enumerated() {
        _ = try await restarted.submit([.createTask(id: "r\(n)", title: "Regar", due: nil)], id: "r\(n)"); p.world.tasks["r\(n)"]?.title = name
        _ = try await restarted.submit([.deleteTask(id: "r\(n)", title: "Regar", due: nil)], id: "r\(n)u", undoes: "r\(n)"); kept[name] = p.world.tasks["r\(n)"] != nil
    }
    try checks.check("undoing takes how often it said as its own, and no other name he gave it (\(kept.filter(\.value).keys.sorted()))", kept == ["Regar (cada lunes)": false, "Regar (entre semana)": false, "Regar (terraza)": true, "Regar (cada lunes) (terraza)": true])

    // On the phone, though it had seen the first.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    let pair = try p.phone.perform([.setTitle(task: "a", from: "Pagar", to: "Cobrar"), .changeBlock(id: "x", from: span(10, 11), to: span(15, 16))]); await p.round()
    p.world.blocks["x"]?.span = span(10, 11); try p.desk.refuse(pair.id, reason: "Google no lo aceptó"); await p.round(); await p.round()
    let first = p.phone.notices.map(\.reason); try p.phone.dismiss(pair.id)
    try p.desk.refuse(pair.id, reason: "Todoist no lo aceptó", back: true); await p.round(); await p.round()
    try checks.check("also on the phone", first == ["Google no lo aceptó"] && p.phone.notices.map(\.reason) == ["Google no lo aceptó. Una parte ya estaba hecha y no se pudo deshacer"])
    try p.phone.dismiss(pair.id); await p.round()
    try checks.check("and there once too", p.phone.notices.isEmpty)
    // Refused while another of its changes waits.
    p = try Pair(); p.world.refuses = { if case .completeTask = $0 { .later("Todoist no responde") } else { nil } }
    let half = try await p.desk.submit([.changeBlock(id: "x", from: span(10, 11), to: span(15, 16)), .completeTask(id: "a", done: true)], id: "half")
    var heard = [String](); p.desk.onLate = { id, why in heard.append(id + ": " + why) }
    let known = try p.desk.refuse("half", reason: "Google no lo aceptó"); p.world.refuses = { _ in nil }; for _ in 0..<400 where p.desk.inboxCount > 0 { await p.desk.sync(); try? await Task.sleep(nanoseconds: 5_000_000) }
    try checks.check("refused while the rest of it waits: it goes back whole and it is told", half.outcome == nil && known && heard == ["half: Google no lo aceptó"]
        && p.world.blocks["x"]?.span == span(10, 11) && p.world.tasks["a"]?.done == false)

    // One change taken out of an order that waits: forgotten for good, also after restarting, by its undo and by a late refusal.
    p = try Pair(); p.world.keeps = true
    let away: (SyncOp) -> SyncResult? = { if case .completeTask = $0 { .later("Todoist no responde") } else { nil } }, a = SyncOp.completeTask(id: "a", done: true), b = SyncOp.completeTask(id: "b", done: true)
    p.world.refuses = away
    let waited = try await p.desk.submit([a, b], id: "two"), out = try await p.desk.drop(b, of: "two")
    p.world.refuses = { _ in nil }
    let reopened = try SyncDesk(transports: ["icloud": p.shelf], store: p.disk, host: p.world, now: { at(9) }); await reopened.sync()
    try checks.check("what was taken out of an order that waits is not done after restarting", waited.outcome == nil && out && p.world.tasks["a"]?.done == true && p.world.tasks["b"]?.done == false && reopened.stands("two"))
    p.world.tasks["b"]?.done = true
    let undoing = try await reopened.submit([.completeTask(id: "b", done: false), .completeTask(id: "a", done: false)], id: "two-u", undoes: "two")
    try checks.check("…nor opened by the undo of the rest, when somebody did it since", undoing.outcome == .done && p.world.tasks["a"]?.done == false && p.world.tasks["b"]?.done == true)
    p.world.tasks["b"]?.done = false; p.world.refuses = away
    _ = try await reopened.submit([a, b, .changeBlock(id: "x", from: span(10, 11), to: span(15, 16))], id: "three"); let gone = try await reopened.drop(b, of: "three")
    p.world.refuses = { _ in nil }
    // Every order starts a pass of its own, and one asked for meanwhile joins it: what is looked at is how it ends.
    func until(_ over: () -> Bool) async { for _ in 0..<400 where !over() { await reopened.sync(); try? await Task.sleep(nanoseconds: 5_000_000) } }
    await until { reopened.stands("three") }
    let rest = p.world.tasks["a"]?.done == true && p.world.blocks["x"]?.span == span(15, 16)
    p.world.tasks["b"]?.done = true; try reopened.refuse("three", reason: "Google no lo aceptó"); await until { reopened.inboxCount == 0 && !reopened.stands("three") }
    try checks.check("…nor by a late refusal, that takes back the rest", gone && rest && p.world.tasks["a"]?.done == false && p.world.blocks["x"]?.span == span(10, 11) && p.world.tasks["b"]?.done == true)

    // A block that became a task, refused, and its task asked for again.
    p = try Pair(); await p.desk.sync(); await p.phone.sync()
    let turned = try await p.desk.submit([.createTask(id: "t-y", title: "Zoo", due: nil)], id: "turned"), swapped = try await p.desk.submit([.createTask(id: "t-y", title: "Zoo", due: nil), .removeBlock(id: "y", title: "Zoo", span: span(12, 13), tasks: [])], id: "swapped")
    try checks.check("the task a block turns into is not made beside it", turned.outcome == .done && swapped.outcome == .done && p.world.created["t-y"] == 1 && p.world.blocks["y"] == nil && p.world.performed["turned/0"] == nil)

    let insisted = try await p.desk.submit([.createBlock(id: "y", title: "Zoo", span: span(12, 13), tasks: [])], id: "insisted")
    try checks.check("nor is the block made beside the task it turned into, when it is asked for again", insisted.outcome == .refused("«Zoo» ya está en la lista") && p.world.blocks["y"] == nil && p.world.tasks["t-y"] != nil)
    let returned = try await p.desk.submit([.createBlock(id: "y", title: "Zoo", span: span(12, 13), tasks: []), .deleteTask(id: "t-y", title: "Zoo", due: nil)], id: "returned")
    try checks.check("and undoing the change brings the block back and takes the task away", returned.outcome == .done && p.world.blocks["y"] != nil && p.world.tasks["t-y"] == nil)

    // Two ways in.
    p = try Pair(); let local = MemorySyncTransport(), claude = try SyncClient(transport: local, queue: Disk(), photo: Disk(), now: { at(9) })
    let both = try SyncDesk(transports: ["icloud": p.shelf, "local": local], store: Disk(), host: p.world, now: { at(9) })
    p.shelf.fault = { .lost }
    try claude.perform([.createBlock(id: "cl", title: "Plan", span: span(16, 17), tasks: [])]); await claude.sync(); await both.sync(); await claude.sync()
    try checks.check("iCloud down does not stop Claude", claude.pending.isEmpty && p.world.blocks["cl"] != nil && both.problem != nil)
    p.shelf.fault = { .none }; await both.sync(); await p.phone.sync()
    try checks.check("and the phone catches up without a new change", p.phone.picture.blocks.contains { $0.id == "cl" })

    // Past midnight, over the photo of the evening before.
    var hour = at(22); let photos = Disk(), queued = Disk()
    p = try Pair(); p.world.clock = hour; let night = try SyncDesk(transports: ["icloud": p.shelf], store: Disk(), host: p.world, now: { hour })
    var early = try SyncClient(transport: p.shelf, queue: queued, photo: photos, now: { hour }); await night.sync(); await early.sync()
    hour = at(32); p.world.clock = hour
    let tomorrow = span(34, 35)
    try early.perform([.changeBlock(id: "x", from: span(10, 11), to: tomorrow)]); try early.perform([.startWork(block: "x", at: hour)])
    // The Mac publishes the new day before it reads the order.
    let ahead = p.shelf.parcels; await night.sync(); await early.sync()
    try checks.check("yesterday's block moved to today stays on screen, started, though the Mac's new day comes first", ahead.isEmpty && early.picture.blocks.first { $0.id == "x" }?.span == tomorrow && early.picture.blocks.first { $0.id == "x" }?.title == "Danza"
        && early.picture.work?.block == "x" && early.picture.blocks.count == 1)
    early = try SyncClient(transport: p.shelf, queue: queued, photo: photos, now: { hour })
    try checks.check("also after closing the app", early.picture.blocks.map(\.id) == ["x"] && early.picture.work?.block == "x")
    await night.sync(); await early.sync()
    try checks.check("and once the Mac has it, what the Mac says", early.pending.isEmpty && early.picture == p.world.picture() && early.picture.blocks.map(\.id) == ["x"])

    // Two stretches with the Mac asleep: its photo comes with the first one ended and the second one not even started.
    var slept = SyncPicture(days: span(0, 24), blocks: [SyncBlock(id: "x", title: "X", span: span(10, 12), worked: 1800, workedUntil: at(10.5), finished: true)])
    slept.apply(.finishWork(block: "x", title: "X", since: at(11), at: at(11.5)), at: at(12))
    var idle = SyncPicture(days: span(0, 24), blocks: [SyncBlock(id: "x", title: "X", span: span(10, 12))], work: SyncWork(block: "x", title: "X", since: nil, done: 600, target: 7200))
    idle.apply(.finishWork(block: "x", title: "X", since: at(11), at: at(11.5)), at: at(12))
    var twice = slept; twice.apply(.finishWork(block: "x", title: "X", since: at(11), at: at(11.5)), at: at(12))
    try checks.check("hours the Mac has not recorded yet are on screen, and the same ones ended twice count once", slept.blocks[0].worked == 3600 && idle.blocks[0].worked == 2400 && twice.blocks[0].worked == 3600)

    // Gestures.
    let picture = SyncPicture(days: span(0, 24), tasks: [SyncTask(id: "a", title: "A"), SyncTask(id: "late", title: "L", due: SyncDue(day: "2026-12-20")), SyncTask(id: "p1", title: "P", due: SyncDue(day: "2026-12-22"), priority: 1), SyncTask(id: "p4", title: "Q", due: SyncDue(day: "2026-12-22"))],
        blocks: [SyncBlock(id: "x", title: "X", span: span(10, 11), tasks: [SyncBlockTask(id: "a", title: "A")]), SyncBlock(id: "y", title: "Y", span: span(22, 23))], work: SyncWork(block: "x", title: "X", since: at(10), target: 3600))
    try checks.check("the list: overdue, by day, by priority; what is in a block ahead is not there", picture.list(now: at(9)).map(\.id) == ["late", "p1", "p4"] && picture.list(now: at(12)).map(\.id) == ["late", "p1", "p4", "a"])
    try checks.check("ending gives back what is undone, for today", SyncGesture.finish(picture.work!, at: at(10.5), in: picture, today: "2026-12-21") == [.finishWork(block: "x", title: "X", since: at(10), at: at(10.5)), .setDue(task: "a", from: nil, to: SyncDue(day: "2026-12-21"))])
    try checks.check("two changes of one value are one", SyncOrder(device: "d", number: 1, at: at(9), ops: [.setDue(task: "a", from: nil, to: SyncDue(day: "1")), .setDue(task: "a", from: SyncDue(day: "1"), to: SyncDue(day: "2"))]).ops == [.setDue(task: "a", from: nil, to: SyncDue(day: "2"))])
    var stretched = picture; stretched.apply(.changeBlock(id: "x", from: span(10, 11), to: span(10, 11.25)), at: at(10))
    try checks.check("+15 min moves the countdown", stretched.work?.remaining(at: at(10.5)) == 45 * 60 && picture.work?.remaining(at: at(10.5)) == 30 * 60)
}

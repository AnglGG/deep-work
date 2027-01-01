import Foundation
@testable import TasksDomain

private let notion = TaskOrigin.notion(workspace: "w", database: "d")

/// Changing a task's project: a field inside its origin; to another one, a copy there before anything leaves here.
func moveChecks(_ checks: Checks, _ root: URL) async throws {
    func world(_ name: String) async throws -> (Harness, FakeSource, String) {
        let h = try Harness(root, name), board = FakeSource()
        board.origin = notion; board.cursorKey = "board"; board.prefix = "n"; board.idempotentCreates = false; board.doubtsCreates = true
        h.board = board; _ = try h.restart()
        h.source.seed("a", title: "Enviar facturas", due: TaskDue(date: "2026-11-09", time: "10:00"))
        h.source.edit("a") { $0.priority = 1; $0.placeID = "p1/s1"; $0.notes = "Con todo"; $0.estimateMinutes = 30 }
        await h.engine.refresh()
        return (h, board, h.local("a").id)
    }
    func move(_ id: String, _ to: TaskOrigin, _ place: String) -> TaskWriteUnit { TaskWriteUnit(title: "Mover", writes: [TaskWrite(.move(to: to, place: place), taskID: id)]) }
    func only(_ h: Harness, _ id: String) -> TaskItem? { h.engine.store.items.count == 1 ? h.engine.store.item(id: id) : nil }

    do {
        let (h, _, id) = try await world("move-inside")
        let unit = await h.engine.confirm(units: [move(id, .todoist, "p2")])[0]
        try checks.check("Another project of the same origin is one more field", unit.status == .applied && h.source.remote["a"]?.placeID == "p2" && h.engine.store.item(id: id)?.placeID == "p2")
        let back = await h.engine.undo(unitID: unit.id)
        try checks.check("…and undoing it puts it back in its section", back?.status == .undone && h.source.remote["a"]?.placeID == "p1/s1")
    }
    do {
        let (h, board, id) = try await world("move-across")
        let first = await h.engine.confirm(units: [TaskWriteUnit(title: "Mover", writes: [TaskWrite(.setTitle("Enviar todas"), taskID: id), TaskWrite(.move(to: notion, place: "Tienda"), taskID: id)])])[0]
        let there = board.remote.values.first
        try checks.check("To another origin it goes with its title, day, hour, priority, length and notes, and leaves the old one",
            first.status == .applied && h.source.remote.isEmpty && board.remote.count == 1 && there?.title == "Enviar todas" && there?.due == TaskDue(date: "2026-11-09", time: "10:00")
            && there?.priority == 1 && there?.estimateMinutes == 30 && there?.notes == "Con todo" && there?.placeID == "Tienda")
        try checks.check("…and is the same task for its blocks", only(h, id)?.origin == notion)
        await h.engine.refresh()
        try checks.check("…also after reading both again", only(h, id)?.origin == notion)
        let after = await h.engine.confirm(units: [TaskWriteUnit(title: "P", writes: [TaskWrite(.setPriority(2), taskID: id)])])[0]
        let refused = await h.engine.undo(unitID: first.id)
        try checks.check("Changed since, going back would lose that: it is refused", after.status == .applied && refused?.status == .undoConflict && board.remote.count == 1 && h.source.remote.isEmpty)
    }
    do {
        let (h, board, id) = try await world("move-back")
        let title = await h.engine.confirm(units: [TaskWriteUnit(title: "T", writes: [TaskWrite(.setTitle("Otro"), taskID: id)])])[0]
        let unit = await h.engine.confirm(units: [move(id, notion, "Tienda")])[0]
        let back = await h.engine.undo(unitID: unit.id)
        try checks.check("Undone, it is whole where it was and nowhere else", back?.status == .undone && board.remote.isEmpty && h.source.remote.count == 1
            && h.source.remote.values.first.map { $0.title == "Otro" && $0.priority == 1 && $0.notes == "Con todo" && $0.placeID == "p1/s1" } == true && only(h, id)?.origin == .todoist)
        let before = await h.engine.undo(unitID: title.id)
        try checks.check("…and what was done before can still be undone", before?.status == .undone && h.source.remote.values.first?.title == "Enviar facturas")
    }
    do {
        let (h, board, id) = try await world("move-refused")
        board.applyErrors = [.rejected(status: 400, message: "no")]
        let unit = await h.engine.confirm(units: [move(id, notion, "Tienda")])[0]
        try checks.check("Refused there, it does not leave here", unit.status == .failed && h.source.remote["a"] != nil && only(h, id)?.origin == .todoist)
    }
    do {
        let (h, board, id) = try await world("move-kept")
        h.source.applyErrors = [.rejected(status: 403, message: "no")]
        let unit = await h.engine.confirm(units: [move(id, notion, "Tienda")])[0]
        try checks.check("If it cannot leave here, the copy goes: never two", unit.status == .failed && h.source.remote["a"] != nil && board.remote.isEmpty)
    }
    do {
        let (h, board, id) = try await world("move-half")
        h.source.applyErrors = Array(repeating: .network("offline"), count: 3)
        let half = await h.engine.confirm(units: [move(id, notion, "Tienda")])[0]
        try checks.check("The network gone half way, it waits with both", half.status == .pending && h.source.remote["a"] != nil && board.remote.count == 1)
        _ = try h.restart(); await h.engine.refresh(); await h.engine.resume()
        try checks.check("…and after opening the app again it ends once", h.engine.status(of: half.id) == .applied && h.source.remote.isEmpty && board.remote.count == 1 && only(h, id)?.origin == notion)
    }
    do {
        let (h, board, id) = try await world("move-edited")
        h.source.applyErrors = Array(repeating: .network("offline"), count: 3)
        let half = await h.engine.confirm(units: [move(id, notion, "Tienda")])[0]
        h.source.edit("a") { $0.title = "Cambiada en el móvil" }
        await h.engine.resume(); await h.engine.resume()
        try checks.check("Edited in the old one while it waited: what arrives is the last", h.engine.status(of: half.id) == .applied && h.source.remote.isEmpty && board.remote.values.map(\.title) == ["Cambiada en el móvil"] && h.engine.store.item(id: id)?.title == "Cambiada en el móvil")
    }
    do {
        let (h, board, id) = try await world("move-doubt")
        board.lostResponses = [.network("lost")]
        let doubt = await h.engine.confirm(units: [move(id, notion, "Tienda")])[0]
        try checks.check("Notion does not say whether it made it: nothing leaves meanwhile", doubt.status == .uncertain && h.source.remote["a"] != nil)
        h.now += 200; await h.engine.refresh(only: "fake"); await h.engine.refresh(only: "board"); await h.engine.resume()
        try checks.check("…it is looked for and goes on, without a second one", h.engine.status(of: doubt.id) == .applied && h.source.remote.isEmpty && board.remote.count == 1 && only(h, id)?.origin == notion)
    }
    do {
        let (h, board, id) = try await world("move-undo-half")
        h.source.applyErrors = Array(repeating: .network("offline"), count: 3)
        let half = await h.engine.confirm(units: [move(id, notion, "Tienda")])[0]
        let back = await h.engine.undo(unitID: half.id)
        try checks.check("Undone half way, one is left, here", back?.status == .undone && h.source.remote.count == 1 && board.remote.isEmpty && only(h, id)?.origin == .todoist)
    }
    do {
        let (h, board, id) = try await world("move-behind")
        h.source.readErrors = Array(repeating: .network("offline"), count: 6)
        _ = await h.engine.confirm(units: [move(id, notion, "Tienda")])
        _ = await h.engine.confirm(units: [TaskWriteUnit(title: "Hecha", writes: [TaskWrite(.complete, taskID: id)])])
        h.source.readErrors = []; await h.engine.resume(); await h.engine.resume()
        try checks.check("Completed while the move waits, it is done where it goes", board.remote.values.map(\.completed) == [true] && h.source.remote.isEmpty && h.engine.pending.isEmpty)
    }
    do {
        let (h, board, id) = try await world("move-parent")
        h.source.seed("b", title: "Paso"); h.source.edit("b") { $0.parentOriginID = "a" }; await h.engine.refresh()
        let unit = await h.engine.confirm(units: [move(id, notion, "Tienda")])[0]
        try checks.check("With subtasks it stays: they would be lost", unit.status == .failed && h.source.remote.count == 2 && board.remote.isEmpty)
    }
}

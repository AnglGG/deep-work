import Foundation
@testable import SoundDomain

func test_shouldReconcileMembership_whenPlaylistChanges(_ c: Checks) throws {
    var queue = PlaybackQueue()
    queue.bag = ["a", "b", "c"]; queue.cursor = 2
    queue.history = ["x", "a", "b", "a"]; queue.currentID = "a"
    queue.reconcile(["c", "b", "d", "b"], permute: { $0 })
    try c.expect("Reconciliation retains first occurrence order", queue.ids == ["c", "b", "d"])
    try c.expect("Removed consumed tracks preserve shuffle position", queue.bag == ["b", "c", "d"] && queue.cursor == 1)
    try c.expect("Removed tracks leave history while next remains unplayed", queue.history == ["b"] && queue.next(shuffle: true, permute: { $0 }) == "c")

    var damaged = PlaybackQueue()
    damaged.bag = ["a", "a", "b"]; damaged.cursor = 99
    damaged.reconcile(["b", "a", "c", "a"], permute: { $0.reversed() })
    try c.expect("Duplicate saved bag rebuilds using the supplied permutation", damaged.bag == ["c", "a", "b"] && damaged.cursor == 0)
    damaged.cursor = -4; damaged.history = ["b", "a", "b", "removed"]
    damaged.reconcile(["a", "b", "c"], permute: { $0 })
    try c.expect("Negative cursor clamps without reordering history", damaged.cursor == 0 && damaged.history == ["b", "a", "b"])
    damaged.reconcile([], permute: { $0 })
    try c.expect("Empty playlist clears membership and history", damaged.ids.isEmpty && damaged.bag.isEmpty && damaged.history.isEmpty && damaged.cursor == 0)
}

import Foundation
@testable import Sessions
import Infrastructure

func unchangedChecks(_ directory: URL) throws {
    try seed(directory)
    let document = CompatibleDocument.open(directory: directory), store = document.sessions()
    let sessions = try owner(store)
    let original = try envelope(directory)["sessions"] as! [[String: Any]]
    try store.save(sessions.archive())
    try expect(try document.pendingSessionEffects().isEmpty, "full archive roundtrip does not normalize unchanged legacy values")
    try sessions.configure(.init(minutes: 25, mode: "stopwatch", kind: "shallow"))
    try expect(try document.pendingSessionEffects().isEmpty,
               "settings-only commit creates no lifecycle effects for unchanged legacy records")
    try expect(NSDictionary(dictionary: ["sessions": original]).isEqual(to: ["sessions": try envelope(directory)["sessions"]!]),
               "settings-only commit preserves raw legacy representation")
    let reopened = try owner(store)
    try reopened.configure(.init(minutes: 50))
    try expect(try document.pendingSessionEffects().isEmpty, "reopened unchanged archive creates no effects")
    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    child.arguments = [directory.path, "--reopen-unchanged"]
    try child.run(); child.waitUntilExit()
    try expect(child.terminationStatus == 0, "separate process reopening does not regenerate lifecycle effects")
    try sessions.start(objective: "Real effect")
    let first = try document.pendingSessionEffects()
    try expect(first.count == 1 && first[0].id == sessions.active?.id, "only changed record enters lifecycle journal")
    try sessions.pause()
    let second = try document.pendingSessionEffects()
    try expect(second.count == 1 && second[0].id == first[0].id && second[0].version != first[0].version,
               "new confirmed lifecycle version replaces older receipt")
    try document.acknowledgeSessionEffect(first[0])
    try expect(try document.pendingSessionEffects() == second, "stale ACK preserves newer concurrent receipt")
    try document.acknowledgeSessionEffect(second[0])
    try expect(try document.pendingSessionEffects().isEmpty, "matching ACK clears only confirmed receipt")
}

func reopenedUnchangedChecks(_ directory: URL) throws {
    let document = CompatibleDocument.open(directory: directory), store = document.sessions()
    let sessions = try owner(store)
    try store.save(sessions.archive())
    try expect(try document.pendingSessionEffects().isEmpty, "fresh document roundtrip has no false effects")
    try sessions.configure(sessions.configuration)
    try expect(try document.pendingSessionEffects().isEmpty, "fresh document settings write has no false effects")
}

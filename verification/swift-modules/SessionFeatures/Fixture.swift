import AppKit
import Sessions
import Infrastructure

final class Clock: SessionClock { var now = 1792872000000.0 }
final class Storage: SessionStorage {
    var value = SessionsArchive(configuration: SessionConfiguration(), active: nil, records: [])
    var fails = false
    func load() throws -> SessionsArchive { value }
    func save(_ archive: SessionsArchive) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        value = archive
    }
}
final class Checks {
    var values: [[String: Any]] = []
    func expect(_ name: String, _ condition: @autoclosure () throws -> Bool) throws {
        let passed = try condition()
        values.append(["name": name, "passed": passed])
        if !passed { throw NSError(domain: name, code: 1) }
    }
}
func capture(_ view: NSView, _ path: URL) throws {
    view.layoutSubtreeIfNeeded()
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
        pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = view.bounds.size
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: path)
}
func legacy(_ directory: URL, mode: String, segmented: Bool) throws -> CompatibleSessionStore {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var active: [String: Any] = ["id":"legacy", "startedAt":"2026-10-24T20:00:00.000Z", "mode":mode,
        "phase":"running", "elapsedMs":12000, "since":1792872000000.0, "targetMs":43200000,
        "checkpointAt":"2026-10-24T20:00:12.000Z"]
    if segmented { active["segments"] = [["start":"2026-10-24T20:00:00.000Z", "end":NSNull(), "elapsedMs":12000]] }
    let document: [String: Any] = ["version":1, "settings":["minutes":37, "mode":mode], "active":active, "sessions":[]]
    try JSONSerialization.data(withJSONObject: document).write(to: directory.appendingPathComponent("state.json"))
    return CompatibleSessionStore(directory: directory)
}

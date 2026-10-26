import AppKit
import Sessions
import Infrastructure
import Contracts
@testable import AppShell

final class Clock: SessionClock { var now = 1792872000000.0 }
final class FailingSessions: SessionStorage {
    let store: CompatibleSessionStore
    var fails = false
    init(_ directory: URL) { store = CompatibleSessionStore(directory: directory) }
    func load() throws -> SessionsArchive { try store.load() }
    func save(_ archive: SessionsArchive) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }
        try store.save(archive)
    }
}
final class FailingAppearance: AppearanceSettingsStorage {
    let port: any AppearanceSettingsStorage
    var fails = false
    init(_ port: any AppearanceSettingsStorage) { self.port = port }
    func load() throws -> [String: StoredValue] { try port.load() }
    func apply(_ patch: SettingsPatch) throws {
        if fails { throw CocoaError(.fileWriteNoPermission) }; try port.apply(patch)
    }
}
final class Pulse: ShellPulseSource {
    var callback: (() -> Void)?
    var starts = 0, stops = 0
    func start(_ pulse: @escaping () -> Void) { callback = pulse; starts += 1 }
    func stop() { callback = nil; stops += 1 }
}
final class Surface: ShellSoundSurface {
    var values: [ShellPresentation] = []
    var sound = ShellSoundPresentation()
    func updateSound(_ value: ShellSoundPresentation) { sound = value }
    var stopped = false
    func update(_ value: ShellPresentation) { values.append(value) }
    func stop() { stopped = true }
}
final class Checks {
    var values: [[String: Any]] = []
    func expect(_ name: String, _ value: @autoclosure () throws -> Bool) throws {
        let passed = try value(); values.append(["name": name, "passed": passed])
        if !passed { throw NSError(domain: name, code: 1) }
    }
}
func seed(_ directory: URL, appearance: String = "system") throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let json = """
    {"version":1,"settings":{"minutes":45,"appearance":"\(appearance)","sound":"silent","calendarEnabled":false,
    "fixtureSetting":{"keep":true}},"sessions":[],"active":null,"calendarDeletions":[{"id":"keep"}],"foreign":"retained"}
    """
    try Data(json.utf8).write(to: directory.appendingPathComponent("state.json"))
}
func key(_ value: String, window: NSWindow, flags: NSEvent.ModifierFlags = .command) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
        windowNumber: window.windowNumber, context: nil, characters: value, charactersIgnoringModifiers: value,
        isARepeat: false, keyCode: 0)!
}
func snapshot(_ view: NSView, _ url: URL) throws {
    view.layoutSubtreeIfNeeded()
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
        pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = view.bounds.size; view.cacheDisplay(in: view.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

func makeShellAppearanceStorage(directory: URL) -> any ShellAppearanceStorage {
    CompatibleDocument.open(directory: directory).appearanceSettings()
}

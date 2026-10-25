import AppKit
import Sessions
import CalendarDomain
import SoundDomain
import AppShell

final class Clock: SessionClock { var now = 1792843200000.0 }
final class CalendarServiceFake: CalendarService {
    var permission = CalendarPermission.fullAccess
    var onChange: (CalendarChange) -> Void = { _ in }
    var events: [CalendarEvent] = [], fails = false, requests = 0
    func requestPermission(_ completion: @escaping (CalendarPermission) -> Void) { requests += 1; if permission == .unknown { permission = .fullAccess }; completion(permission) }
    func calendars() throws -> [CalendarOption] { [CalendarOption(id: "work", title: "Trabajo"), CalendarOption(id: "readonly", title: "Lectura", writable: false)] }
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] { events }
    func save(_ fields: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent {
        if fails { throw CocoaError(.fileWriteUnknown) }
        var value = fields; value.eventID = expected?.eventID ?? UUID().uuidString
        events.removeAll { $0.eventID == value.eventID }; events.append(value); return value
    }
    func delete(_ expected: CalendarEvent) throws { if fails { throw CocoaError(.fileWriteUnknown) }; events.removeAll { $0.eventID == expected.eventID } }
}
@MainActor final class Engine: SoundEngine {
    var snapshot = SoundPlayback()
    var tracks = [SoundTrack(id: "one", title: "Una pista")]
    var onChange: (() -> Void)?
    var fails = false
    var sent: [SoundEngineCommand] = []
    var confirmed: () -> Bool = { true }
    func send(_ command: SoundEngineCommand) throws {
        if fails { throw NSError(domain: "Fixture de sonido no disponible", code: 1) }
        sent.append(command)
        switch command {
        case .play:
            guard confirmed() else { throw NSError(domain: "Unconfirmed session before sound", code: 1) }
            snapshot.playing = true
        case .pause, .stop: snapshot.playing = false
        case .connect(let url): snapshot.sourceURL = url; snapshot.connected = true
        case .loadLocal(_, let id): snapshot.trackID = id; snapshot.connected = true
        default: break
        }
        onChange?()
    }
    func importFiles(_ urls: [URL]) throws -> SoundImportResult { SoundImportResult(imported: [], rejected: []) }
}
final class Pulse: ShellPulseSource {
    var action: (() -> Void)?, starts = 0
    func start(_ pulse: @escaping () -> Void) { starts += 1; action = pulse }
    func stop() { action = nil }
}
func find(_ title: String, in view: NSView) -> NSButton? {
    if let button = view as? NSButton, button.title == title { return button }
    for child in view.subviews { if let result = find(title, in: child) { return result } }
    return nil
}
func snapshot(_ view: NSView, _ url: URL) throws {
    view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try png.write(to: url)
}

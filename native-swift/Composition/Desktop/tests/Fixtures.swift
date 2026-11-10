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
    var rejectedCreates: Set<String> = []
    func requestPermission(_ completion: @escaping (CalendarPermission) -> Void) { requests += 1; if permission == .unknown { permission = .fullAccess }; completion(permission) }
    func calendars() throws -> [CalendarOption] { [CalendarOption(id: "work", title: "Trabajo"), CalendarOption(id: "readonly", title: "Lectura", writable: false)] }
    /// A read still on its way, as the first one after launch.
    var loading = false
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] { if loading { throw CalendarFailure.loading }; return events }
    func save(_ fields: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent {
        if fails || (expected == nil && rejectedCreates.contains(fields.title)) { throw CocoaError(.fileWriteUnknown) }
        var value = fields; value.eventID = expected?.eventID ?? UUID().uuidString
        events.removeAll { $0.eventID == value.eventID }; events.append(value); return value
    }
    func delete(_ expected: CalendarEvent) throws { if fails { throw CocoaError(.fileWriteUnknown) }; events.removeAll { $0.eventID == expected.eventID } }
    /// Series writes as Google takes them («Este y los siguientes», «Todos»), recorded with their scope.
    var series: [(eventID: String, scope: CalendarScope, deleted: Bool)] = []
    var editsOccurrences: Bool { true }
    /// Google-like access: losing `permission` reads as «signin» (Reconectar Google).
    var signsIn = false
    func saveSeries(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope) throws -> CalendarEvent {
        series.append((occurrence.eventID, scope, false)); return try save(fields, replacing: occurrence)
    }
    func deleteSeries(_ occurrence: CalendarEvent, scope: CalendarScope) throws { series.append((occurrence.eventID, scope, true)); try delete(occurrence) }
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
/// The view as its window draws it (in the window's colour space), converted to sRGB RGBA bytes.
func srgbPixels(_ view: NSView) -> [UInt8] {
    view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return [] }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    guard let image = bitmap.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let data = context.data else { return [] }
    return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: image.width * image.height * 4))
}
func snapshot(_ view: NSView, _ url: URL) throws {
    view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
    view.cacheDisplay(in: view.bounds, to: bitmap)
    guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try png.write(to: url)
}

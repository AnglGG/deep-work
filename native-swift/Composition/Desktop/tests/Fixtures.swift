import AppKit
import Sessions
import CalendarDomain
import AppShell

/// Saturday 24 October 2026, 14:00 wherever the Mac is: every check speaks of hours of the day, as a person would.
final class Clock: SessionClock {
    static let start = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 24, hour: 14))!
    var now = Clock.start.timeIntervalSince1970 * 1000
}
final class CalendarServiceFake: CalendarService {
    var permission = CalendarPermission.fullAccess
    var onChange: (CalendarChange) -> Void = { _ in }
    var events: [CalendarEvent] = [], fails = false, requests = 0
    var rejectedCreates: Set<String> = [], rejectedMoves: Set<String> = []
    /// Titles of the changes Google wrote to somebody about: only with his yes, as at the real door (`GoogleCalendarBackend.agreed`).
    var told: [String] = []
    private func agreed(_ fields: CalendarEvent, over expected: CalendarEvent?, scope: CalendarScope = .this) throws -> CalendarEvent {
        var value = fields; value.tellsGuests = false
        guard fields.guestsTold(over: expected, scope: scope) > 0 else { return value }
        guard fields.tellsGuests else { throw CalendarFailure.invalid("Tiene invitados y Google les escribiría.") }
        told.append(fields.title); return value
    }
    func requestPermission(_ completion: @escaping (CalendarPermission) -> Void) { requests += 1; if permission == .unknown { permission = .fullAccess }; completion(permission) }
    func calendars() throws -> [CalendarOption] { [CalendarOption(id: "work", title: "Trabajo"), CalendarOption(id: "readonly", title: "Lectura", writable: false)] }
    /// A read still on its way, as the first one after launch.
    var loading = false
    var outdated: String?, gap: CalendarGap?, synced = 0
    func missing(_ ids: [String]) -> CalendarGap? { gap }
    func syncNow(force: Bool) { synced += 1 }
    /// A token Google no longer accepts while it is still stored: reads answer «permission» (Reconectar Google) and
    /// writes still queue, as Google's outbox keeps them.
    var readDenied = false
    func read(start: Date, end: Date, calendarIDs: [String]) throws -> [CalendarEvent] {
        if loading { throw CalendarFailure.loading }
        if readDenied { throw CalendarFailure.permission }
        return events
    }
    /// Google's shown create: the event is answered at once and the write confirmed later on the main queue. Off by default.
    var createsShown = false, refusesShown = false
    /// A series with a change still on its way: what it refuses.
    var holding: Set<CalendarScope> = []
    func held(_ occurrence: CalendarEvent, to fields: CalendarEvent?) -> Set<CalendarScope> { holding }
    func createInBackground(_ fields: CalendarEvent, completion: @escaping (Result<CalendarEvent, Error>) -> Void) throws -> CalendarEvent? {
        guard createsShown else { return nil }
        let saved = try save(fields, replacing: nil)
        DispatchQueue.main.async {
            if self.refusesShown {
                self.events.removeAll { $0.eventID == saved.eventID }
                completion(.failure(CocoaError(.fileWriteUnknown)))
            } else { completion(.success(saved)) }
        }
        return saved
    }
    /// Seconds each write waits, as Google's round trip does.
    var writeDelay: TimeInterval = 0
    func save(_ fields: CalendarEvent, replacing expected: CalendarEvent?) throws -> CalendarEvent { try save(fields, replacing: expected, scope: .this) }
    private func save(_ fields: CalendarEvent, replacing expected: CalendarEvent?, scope: CalendarScope) throws -> CalendarEvent {
        if writeDelay > 0 { Thread.sleep(forTimeInterval: writeDelay) }
        if fails || (expected == nil && rejectedCreates.contains(fields.title)) { throw CocoaError(.fileWriteUnknown) }
        var value = try agreed(fields, over: expected, scope: scope); value.eventID = expected?.eventID ?? UUID().uuidString
        events.removeAll { $0.eventID == value.eventID }; events.append(value); return value
    }
    /// With `writeDelay`, writes answer from another thread as Google does (`saveInBackground`).
    var savesInBackground: Bool { writeDelay > 0 }
    /// Google's versions: a write whose expected event is not the stored one (another `lastModified`) is a conflict, as
    /// the write boundary's revalidation answers, and each saved write gets a new `lastModified`.
    var versioned = false
    private var version = 0
    /// Changes sent and not answered yet: now, and the most there have been at once.
    private(set) var unanswered = 0; var mostUnanswered = 0
    func saveInBackground(_ asked: CalendarEvent, replacing expected: CalendarEvent?,
                          completion done: @escaping (Result<CalendarEvent, Error>) -> Void) {
        guard let expected else { done(Result { try save(asked, replacing: nil) }); return }
        if versioned, events.first(where: { $0.eventID == expected.eventID })?.fingerprint != expected.fingerprint {
            DispatchQueue.main.async { done(.failure(CalendarFailure.conflict("Conflicto: la ocurrencia cambió. Revísala antes de editar."))) }
            return
        }
        let fields: CalendarEvent
        do { fields = try agreed(asked, over: expected) } catch { DispatchQueue.main.async { done(.failure(error)) }; return }
        if let index = events.firstIndex(where: { $0.eventID == expected.eventID }) { events[index] = fields }
        let delay = writeDelay, failing = fails || rejectedMoves.contains(expected.title)
        unanswered += 1; mostUnanswered = max(mostUnanswered, unanswered)
        // Answered in the order they were sent, as Google's own queue does.
        do {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
                unanswered -= 1
                if failing { events.removeAll { $0.eventID == expected.eventID }; events.append(expected); done(.failure(CocoaError(.fileWriteUnknown))) }
                else {
                    var saved = fields
                    if versioned, let index = events.firstIndex(where: { $0.eventID == expected.eventID }) {
                        version += 1; saved = events[index]; saved.lastModified = "google-v\(version)"; events[index] = saved
                    }
                    done(.success(saved))
                }
            }
        }
    }
    /// Google's delete: gone at once, answered later; a title in `rejectedMoves` is refused and comes back.
    var deletesLate = false
    func deleteInBackground(_ expected: CalendarEvent, completion: @escaping (Error?) -> Void) throws -> Bool {
        guard deletesLate else { return false }
        events.removeAll { $0.eventID == expected.eventID }
        let refused = rejectedMoves.contains(expected.title)
        DispatchQueue.main.asyncAfter(deadline: .now() + writeDelay) { [self] in
            if refused { events.append(expected) }
            completion(refused ? CocoaError(.fileWriteUnknown) : nil)
        }
        return true
    }
    func delete(_ expected: CalendarEvent) throws { if fails { throw CocoaError(.fileWriteUnknown) }; events.removeAll { $0.eventID == expected.eventID } }
    /// Series writes as Google takes them («Este y los siguientes», «Todos»), recorded with their scope.
    var series: [(eventID: String, scope: CalendarScope, deleted: Bool)] = []
    var editsOccurrences: Bool { true }
    /// Google-like access: losing `permission` reads as «signin» (Reconectar Google).
    var signsIn = false
    func saveSeries(_ fields: CalendarEvent, occurrence: CalendarEvent, scope: CalendarScope) throws -> CalendarEvent {
        series.append((occurrence.eventID, scope, false)); return try save(fields, replacing: occurrence, scope: scope)
    }
    func deleteSeries(_ occurrence: CalendarEvent, scope: CalendarScope) throws { series.append((occurrence.eventID, scope, true)); try delete(occurrence) }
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

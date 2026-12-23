import Foundation

public struct CalendarEvent: Codable, Equatable, Sendable {
    public var eventID = "", externalID = "", calendarID = "", calendarTitle = ""
    public var title = "", start = "", end = "", notes = "", url = "", location = ""
    public var seriesID = "", originalStart = "", lastModified = "", eventType = ""
    public var allDay = false, recurrent = false, editable = true, isOwn = true
    /// A room is booked for it: Google keeps it, and an event made again comes without it.
    public var hasRoom = false
    public var hasOtherAttendees = false, cancelled = false, declined = false
    /// Google's event colour «1»–«11» (BloqueEditor); "" is the calendar's own colour.
    public var colorID = ""
    /// Guests as Google lists them; on a write, the guests to keep or invite.
    public var attendees: [CalendarAttendee] = []
    /// The Google Meet link; `addMeet` asks Google to create one on the next write.
    public var meetURL = "", addMeet = false
    /// The series' rule lines («RRULE:FREQ=WEEKLY;BYDAY=MO»), on every occurrence of a series; on a create, the new rule.
    public var recurrence: [String] = []
    /// Minutes before the start of its first popup reminder, when it has one.
    public var reminderMinutes: Int?
    /// Only on a write: Ángel has seen that this change writes to its guests. Never kept: it is taken off at the door
    /// (`GoogleCalendarBackend.agreed`) and not read back from disk, so it is no good for the next change.
    public var tellsGuests = false
    public init(eventID: String = "", calendarID: String, title: String, start: String, end: String) {
        self.eventID = eventID; self.calendarID = calendarID; self.title = title
        self.start = start; self.end = end
    }
    public var occurrenceKey: String { eventID + "@" + (originalStart.isEmpty ? start : originalStart) }
    public var planKey: String {
        let values = [calendarID, externalID.isEmpty ? eventID : externalID, recurrent ? (originalStart.isEmpty ? start : originalStart) : ""]
        return PlanKeys.key(values)
    }
    /// Nothing moves or deletes it by itself: Google would write to its guests or free its room.
    public var staysPut: Bool { hasOtherAttendees || hasRoom }
    /// Own, with nobody else and no room: the only events a session may rewrite with what was worked.
    public var ownedWithoutGuests: Bool { isOwn && editable && !staysPut && !cancelled && !declined }
    /// Own and writable, guests or not: what the organizer's blocks may change (Google sends the invitations).
    public var ownedEditable: Bool { isOwn && editable && !cancelled && !declined }
    /// The other people in it: neither him nor a room.
    var others: Set<String> { Set(attendees.filter { !$0.isSelf }.map { $0.email.lowercased() }) }
    public var shared: Bool { hasOtherAttendees || !others.isEmpty }
    /// Who they are is known, and not only that there are some.
    public var guestsListed: Bool { !others.isEmpty }
    /// Somebody is in it who was not in `seen`.
    public func newcomers(since seen: CalendarEvent) -> Bool { shared && !seen.shared || !others.isSubset(of: seen.others) }
    /// How many people Google would write to if this replaced `before` (nil: a new event): the ones in it before or after, when it
    /// changes what an email is for. 0 for what only Ángel has (a colour, the linked task, a reminder) and for the description: they do
    /// see it there, but it is no news. «Este y los siguientes» makes another series, and with it another link. At least 1: how many
    /// may not be known (`guestsListed`).
    public func guestsTold(over before: CalendarEvent?, scope: CalendarScope = .this) -> Int {
        guard shared || before?.shared == true else { return 0 }
        if let before {
            func when(_ event: CalendarEvent) -> [Date?] { [CalendarDates.parse(event.start), CalendarDates.parse(event.end)] }
            guard when(self) != when(before) || allDay != before.allDay || title != before.title || location != before.location || others != before.others
                    || meetURL != before.meetURL || addMeet && !before.addMeet || calendarID != before.calendarID
                    || scope == .following && before.recurrent && !before.meetURL.isEmpty || recurrence != before.recurrence else { return 0 }
        }
        return max(1, others.union(before?.others ?? []).count)
    }
    public var isSegment: Bool { url.hasPrefix("deepwork://session/") || notes.contains("deepwork-session:") }
    public var fingerprint: String {
        let fields = [start, end, title, notes, url, lastModified, String(ownedWithoutGuests), String(recurrent)]
        return String(decoding: try! JSONEncoder().encode(fields), as: UTF8.self)
    }
}
/// A guest of an event: Google's `attendees` entry.
public struct CalendarAttendee: Codable, Equatable, Sendable {
    public var email: String, name: String
    /// «accepted», «declined», «tentative», «needsAction».
    public var status: String
    public var organizer: Bool, isSelf: Bool
    public init(email: String, name: String = "", status: String = "needsAction", organizer: Bool = false, isSelf: Bool = false) {
        self.email = email; self.name = name; self.status = status; self.organizer = organizer; self.isSelf = isSelf
    }
}

public struct CalendarOption: Codable, Equatable, Sendable {
    public let id: String, title: String, source: String
    public let writable: Bool, isDefault: Bool
    public init(id: String, title: String, source: String = "", writable: Bool = true, isDefault: Bool = false) {
        self.id = id; self.title = title; self.source = source; self.writable = writable; self.isDefault = isDefault
    }
}

/// `planKey` is asked for every event and every worked session on each render and each session change: the JSON
/// text of the same three values is built once.
enum PlanKeys {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var keys: [[String]: String] = [:]
    static func key(_ values: [String]) -> String {
        lock.lock(); defer { lock.unlock() }
        if let key = keys[values] { return key }
        let data = try! JSONEncoder().encode(values)
        let key = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
        if keys.count >= 4096 { keys.removeAll(keepingCapacity: true) }
        keys[values] = key
        return key
    }
}

import Foundation

public struct CalendarEvent: Codable, Equatable, Sendable {
    public var eventID = "", externalID = "", calendarID = "", calendarTitle = ""
    public var title = "", start = "", end = "", notes = "", url = "", location = ""
    public var seriesID = "", originalStart = "", lastModified = "", eventType = ""
    public var allDay = false, recurrent = false, editable = true, isOwn = true
    public var hasOtherAttendees = false, cancelled = false, declined = false
    public init(eventID: String = "", calendarID: String, title: String, start: String, end: String) {
        self.eventID = eventID; self.calendarID = calendarID; self.title = title
        self.start = start; self.end = end
    }
    public var occurrenceKey: String { eventID + "@" + (originalStart.isEmpty ? start : originalStart) }
    public var planKey: String {
        let values = [calendarID, externalID.isEmpty ? eventID : externalID, recurrent ? (originalStart.isEmpty ? start : originalStart) : ""]
        let data = try! JSONEncoder().encode(values)
        return String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
    }
    public var ownedWithoutGuests: Bool { isOwn && editable && !hasOtherAttendees && !cancelled && !declined }
    public var isSegment: Bool { url.hasPrefix("deepwork://session/") || notes.contains("deepwork-session:") }
    public var fingerprint: String {
        let fields = [start, end, title, notes, url, lastModified, String(ownedWithoutGuests), String(recurrent)]
        return String(decoding: try! JSONEncoder().encode(fields), as: UTF8.self)
    }
}
public struct CalendarOption: Codable, Equatable, Sendable {
    public let id: String, title: String, source: String
    public let writable: Bool, isDefault: Bool
    public init(id: String, title: String, source: String = "", writable: Bool = true, isDefault: Bool = false) {
        self.id = id; self.title = title; self.source = source; self.writable = writable; self.isDefault = isDefault
    }
}

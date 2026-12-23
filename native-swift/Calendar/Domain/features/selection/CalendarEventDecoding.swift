import Foundation

extension CalendarEvent {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: EventField.self)
        func text(_ key: String) throws -> String { try c.decodeIfPresent(String.self, forKey: EventField(key)) ?? "" }
        func flag(_ key: String, _ fallback: Bool = false) throws -> Bool { try c.decodeIfPresent(Bool.self, forKey: EventField(key)) ?? fallback }
        self.init(eventID: try text("eventID"), calendarID: try text("calendarID"), title: try text("title"), start: try text("start"), end: try text("end"))
        externalID = try text("externalID"); calendarTitle = try text("calendarTitle"); notes = try text("notes")
        url = try text("url"); location = try text("location"); seriesID = try text("seriesID")
        originalStart = try text("originalStart"); lastModified = try text("lastModified"); eventType = try text("eventType")
        allDay = try flag("allDay"); recurrent = try flag("recurrent"); editable = try flag("editable", true)
        isOwn = try flag("isOwn"); hasOtherAttendees = try flag("hasOtherAttendees"); hasRoom = try flag("hasRoom")
        cancelled = try flag("cancelled"); declined = try flag("declined")
        // BloqueEditor fields; events saved before them decode with the defaults.
        colorID = try text("colorID"); meetURL = try text("meetURL"); addMeet = try flag("addMeet")
        attendees = try c.decodeIfPresent([CalendarAttendee].self, forKey: EventField("attendees")) ?? []
        recurrence = try c.decodeIfPresent([String].self, forKey: EventField("recurrence")) ?? []
        reminderMinutes = try c.decodeIfPresent(Int.self, forKey: EventField("reminderMinutes"))
    }
}
private struct EventField: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ text: String) { stringValue = text }
    init?(stringValue: String) { self.init(stringValue) }
    init?(intValue: Int) { return nil }
}

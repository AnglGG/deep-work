import PhoneCore

/// The one way to write from outside the app: the shortcut and the share sheet.
enum Capturing {
    static let reader: CaptureReading = CaptureParserReader()
    /// Says where it went, or nil if there was nothing to write.
    static func save(_ text: String, link: SharedLink? = nil) async throws -> String? {
        var said: String?
        let agenda = try Place.store.update { a in
            a.settle(now: Place.now, Place.calendar)
            let what = reader.read(text, link: link, now: Place.now, calendar: Place.calendar, projects: a.projects)
            guard what.target != .nothing else { return }
            let card = a.capture(what, now: Place.now, Place.calendar)
            said = what.title + ". " + card.saved
            // Only the app can ask for permission: it does when it opens.
            if card.tint == .dated || card.tint == .remember { Place.shared?.set(true, forKey: "avisar") }
        }
        if said != nil {
            Place.changed()
            // A file that began again does not know the notices there were.
            if agenda.lost != true { await Notices.shared.schedule(agenda) }
        }
        return said
    }
}

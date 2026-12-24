import PhoneCore

/// The one way to write from outside the app: the shortcut and the share sheet.
enum Capturing {
    static let reader: CaptureReading = CaptureParserReader()
    /// Says where it went, or nil if there was nothing to write.
    static func save(_ text: String, link: SharedLink? = nil) async throws -> String? {
        var said: String?
        try Place.store.update { a in
            a.settle(now: Place.now, Place.calendar)
            guard let link else {
                var session = CaptureSession(text)
                let cards = session.write(to: &a, finished: true, with: reader, now: Place.now, Place.calendar)
                guard let first = session.made.first else { return }
                said = cards.count == 1 ? first.title + ". " + first.place : session.said + ": " + session.made.map(\.title).formatted(.list(type: .and).locale(Place.calendar.locale!))
                if cards.contains(where: { $0.tint != .list }) { Place.shared?.set(true, forKey: "avisar") }
                return
            }
            let what = reader.read(text, link: link, now: Place.now, calendar: Place.calendar, projects: a.projects)
            guard what.target != .nothing else { return }
            let card = a.capture(what, now: Place.now, Place.calendar)
            said = what.title + ". " + card.saved
            // Only the app can ask for the notices: it does with the first thing he does in it.
            if card.tint != .list { Place.shared?.set(true, forKey: "avisar") }
        }
        if said != nil { Place.changed(); await Place.deliver(); await Notices.shared.schedule() }
        return said
    }
}

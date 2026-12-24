import Foundation

/// «Unirse»: the link of a meeting, and which one can be joined now. Pure; nothing here opens anything.
public enum CalendarMeeting {
    /// Minutes before its start from which a meeting can be joined.
    public static let lead: TimeInterval = 5 * 60

    /// The event's own video link, or the first Zoom, Teams or Meet meeting in its place, url or notes. Only https.
    public static func link(_ event: CalendarEvent) -> URL? {
        let texts = [event.meetURL, event.location, event.url, event.notes]
        if let known = lock.withLock({ found[texts] }) { return known }
        let url = https(event.meetURL) ?? texts.dropFirst().lazy.flatMap(links).first(where: isMeeting)
        lock.withLock {
            if found.count >= 1024 { found.removeAll(keepingCapacity: true) }
            found.updateValue(url, forKey: texts)
        }
        return url
    }
    /// Asked for every meeting still to come each time the window is drawn: each one's words are read once.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var found: [[String]: URL?] = [:]
    /// The meetings that can be joined at `now`, each from five minutes before its start until it ends. Where only one fits,
    /// the first: the one that starts last, so the one about to begin goes before the one under way.
    public static func open(in events: [CalendarEvent], now: Date) -> [(event: CalendarEvent, url: URL)] {
        spans(events) { $0.addingTimeInterval(-lead) <= now && now < $1 }
            .sorted { $0.start != $1.start ? $0.start > $1.start : $0.event.eventID < $1.event.eventID }.map { ($0.event, $0.url) }
    }
    /// When `open` can next change.
    public static func nextChange(in events: [CalendarEvent], after now: Date) -> Date? {
        spans(events) { now < $1 }.flatMap { [$0.start.addingTimeInterval(-lead), $0.end] }.filter { $0 > now }.min()
    }

    /// The link is looked for in the notes of the events at a wanted time, not in every one of the day's.
    private static func spans(_ events: [CalendarEvent], wanted: (_ start: Date, _ end: Date) -> Bool) -> [(event: CalendarEvent, url: URL, start: Date, end: Date)] {
        events.compactMap { event in
            guard !event.allDay, !event.cancelled, !event.declined, !event.isSegment,
                  let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > start, wanted(start, end),
                  let url = link(event) else { return nil }
            return (event, url, start, end)
        }
    }
    private static func https(_ text: String) -> URL? {
        guard let parts = URLComponents(string: text), parts.scheme?.lowercased() == "https", parts.user == nil, parts.host?.isEmpty == false else { return nil }
        return parts.url
    }
    /// The https links of a text, also inside HTML (Google's notes).
    private static func links(_ text: String) -> [URL] {
        text.split { $0.isWhitespace || "\"'<>()[]".contains($0) }.compactMap { word in
            guard let start = word.range(of: "https://", options: .caseInsensitive) else { return nil }
            let link = String(word[start.lowerBound...]).replacingOccurrences(of: "&amp;", with: "&")
            return https(link.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:")))
        }
    }
    /// A room, not any page of the service: an invitation also links its help and its phone numbers.
    private static func isMeeting(_ url: URL) -> Bool {
        let host = url.host?.lowercased() ?? "", path = url.path.lowercased()
        func starts(_ prefixes: String...) -> Bool { prefixes.contains { path.hasPrefix($0) && path.count > $0.count } }
        if host == "meet.google.com" { return starts("/") }
        if host == "teams.microsoft.com" || host == "teams.live.com" { return starts("/l/meetup-join/", "/meet/") }
        return (host == "zoom.us" || host.hasSuffix(".zoom.us")) && starts("/j/", "/my/", "/w/", "/s/")
    }
}

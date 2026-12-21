import Foundation

/// The block editor's natural time at the end of the title (Editores relajados, variant A): «Estudiar Redes mañana 17-18»,
/// «Examen lun 10:45-12», «Gym vie a las 9», «Llamar 18:30». A day alone keeps the block's hours; a start alone keeps
/// its length. A bare number is read as an hour only after a day word or «a las» («Práctica 3» stays a title).
enum PlannerWhen {
    struct Parsed: Equatable {
        /// The title without the time words.
        var title: String
        /// The day picked, nil: the block's own day.
        var day: Date?
        /// Minutes from midnight.
        var start: Int?, end: Int?
    }

    static func parse(_ text: String, today: Date, calendar: Calendar) -> Parsed? {
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard words.count >= 2 else { return nil }
        func folded(_ word: String) -> String {
            word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES"))
                .trimmingCharacters(in: CharacterSet(charactersIn: ",."))
        }
        var start: Int?, end: Int?, strongTime = false
        // Time: «17-18», «10:45–12», «17 a 18», «17 - 18», «a las 9», «18:30», «10h».
        if let last = words.last {
            let parts = folded(last).split(whereSeparator: { $0 == "-" || $0 == "–" }).map(String.init)
            if parts.count == 2, let a = clock(parts[0]), let b = clock(parts[1]) {
                start = a.minutes; end = b.minutes; strongTime = true; words.removeLast()
            } else if words.count >= 3, let b = clock(folded(last)), ["-", "–", "a"].contains(folded(words[words.count - 2])),
                      let a = clock(folded(words[words.count - 3])) {
                start = a.minutes; end = b.minutes; strongTime = true; words.removeLast(3)
            } else if let a = clock(folded(last)) {
                if words.count >= 3, folded(words[words.count - 2]) == "las", folded(words[words.count - 3]) == "a" {
                    start = a.minutes; strongTime = true; words.removeLast(3)
                } else {
                    start = a.minutes; strongTime = a.explicit; words.removeLast()
                }
            }
        }
        // Day: «hoy», «mañana», «pasado mañana», a weekday (or its first three letters) or «d/m».
        var day: Date?
        let base = calendar.startOfDay(for: today)
        if let last = words.last {
            let word = folded(last)
            if word == "hoy" { day = base; words.removeLast() }
            else if word == "manana" || word == "mnn" {
                if words.count >= 2, folded(words[words.count - 2]) == "pasado" { day = calendar.date(byAdding: .day, value: 2, to: base); words.removeLast(2) }
                else { day = calendar.date(byAdding: .day, value: 1, to: base); words.removeLast() }
            } else if let weekday = weekday(word) {
                let offset = (weekday - calendar.component(.weekday, from: base) + 7) % 7
                day = calendar.date(byAdding: .day, value: offset, to: base); words.removeLast()
            } else if let date = shortDate(word, near: base, calendar: calendar) { day = date; words.removeLast() }
        }
        // A bare hour needs a day before it; otherwise it is part of the title.
        if start != nil, !strongTime, day == nil { return nil }
        guard day != nil || start != nil, !words.isEmpty else { return nil }
        if let s = start, let e = end, e <= s, e < 24 * 60 { end = e + 24 * 60 }
        return Parsed(title: words.joined(separator: " "), day: day, start: start, end: end)
    }

    /// «9», «09», «9:30», «9.30», «9h», «24»: minutes and whether it was written as a time (with «:» or «h»).
    static func clock(_ text: String) -> (minutes: Int, explicit: Bool)? {
        var value = text, explicit = false
        if value.hasSuffix("h") { value.removeLast(); explicit = true }
        let parts = value.split(whereSeparator: { $0 == ":" || $0 == "." }).map(String.init)
        guard (1...2).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let hour = Int(parts[0]), parts[0].count <= 2, hour <= 24 else { return nil }
        let minute = parts.count == 2 ? Int(parts[1]) ?? -1 : 0
        guard parts.count == 1 || parts[1].count == 2, (0..<60).contains(minute), hour < 24 || minute == 0 else { return nil }
        return (hour * 60 + minute, explicit || parts.count == 2)
    }
    /// Calendar weekday (1 = domingo) of «lunes», «lun», «mie»…
    static func weekday(_ word: String) -> Int? {
        let names = ["domingo", "lunes", "martes", "miercoles", "jueves", "viernes", "sabado"]
        if let index = names.firstIndex(of: word) { return index + 1 }
        if word.count == 3, let index = names.firstIndex(where: { $0.hasPrefix(word) }) { return index + 1 }
        return nil
    }
    /// «25/12» (this year, or next if it has passed).
    static func shortDate(_ word: String, near today: Date, calendar: Calendar) -> Date? {
        let parts = word.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 2, (1...31).contains(parts[0]), (1...12).contains(parts[1]) else { return nil }
        var components = calendar.dateComponents([.year], from: today)
        components.day = parts[0]; components.month = parts[1]
        guard let date = calendar.date(from: components) else { return nil }
        return date < calendar.startOfDay(for: today) ? calendar.date(byAdding: .year, value: 1, to: date) : date
    }
}

import AppKit

enum PlannerDates {
    private struct FormatterKey: Hashable { let format: String, calendar: Calendar }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var formatters: [FormatterKey: DateFormatter] = [:]
    /// One formatter per format and calendar: every render titles each visible day, and building a formatter costs
    /// far more than using it. Callers only format with it.
    static func formatter(_ format: String, _ calendar: Calendar) -> DateFormatter {
        lock.lock(); defer { lock.unlock() }
        let key = FormatterKey(format: format, calendar: calendar)
        if let known = formatters[key] { return known }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone; formatter.dateFormat = format
        if formatters.count >= 32 { formatters.removeAll() }
        formatters[key] = formatter
        return formatter
    }
    /// «lun», the day's number apart.
    static func weekday(_ day: Date, calendar: Calendar) -> String { formatter("EEE", calendar).string(from: day).replacingOccurrences(of: ".", with: "") }
    /// «lun 9».
    static func dayTitle(_ day: Date, calendar: Calendar) -> String {
        formatter("EEE d", calendar).string(from: day).replacingOccurrences(of: ".", with: "")
    }
    /// «Lunes, 9 de noviembre», «9 – 15 de noviembre», «30 nov – 6 dic», with the years when a range crosses them.
    static func rangeTitle(mode: PlannerMode, anchor: Date, calendar: Calendar) -> String {
        let days = PlannerGeometry.days(mode: mode, anchor: anchor, calendar: calendar), first = days[0], last = days[days.count - 1]
        func text(_ format: String, _ day: Date) -> String { formatter(format, calendar).string(from: day).replacingOccurrences(of: ".", with: "") }
        if mode == .day { return text("EEEE, d 'de' MMMM", first).capitalizedFirst }
        if !calendar.isDate(first, equalTo: last, toGranularity: .year) { return text("d MMM yyyy", first) + " – " + text("d MMM yyyy", last) }
        if calendar.isDate(first, equalTo: last, toGranularity: .month) { return text("d", first) + " – " + text("d 'de' MMMM", last) }
        return text("d MMM", first) + " – " + text("d MMM", last)
    }
    /// The window's title in ink and grey: «Lunes 21» · «diciembre» (with its year when it is not this one); «14 – 20» ·
    /// «de diciembre»; a range across two months is all ink.
    static func rangeWords(mode: PlannerMode, anchor: Date, now: Date, calendar: Calendar) -> (ink: String, quiet: String) {
        let days = PlannerGeometry.days(mode: mode, anchor: anchor, calendar: calendar), first = days[0], last = days[days.count - 1]
        func text(_ format: String, _ day: Date) -> String { formatter(format, calendar).string(from: day).replacingOccurrences(of: ".", with: "") }
        let year = calendar.isDate(last, equalTo: now, toGranularity: .year) ? "" : text(" 'de' yyyy", last)
        if mode == .day { return (text("EEEE d", first).capitalizedFirst, text("MMMM", first) + year) }
        if calendar.isDate(first, equalTo: last, toGranularity: .month) { return (text("d", first) + " – " + text("d", last), (mode == .week ? "de " : "") + text("MMMM", last) + year) }
        return (text("d MMM", first) + " –" + (mode == .week ? " " + text("d MMM", last) : ""), mode == .week ? year.trimmingCharacters(in: .whitespaces) : text("d MMM", last) + year)
    }
}

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

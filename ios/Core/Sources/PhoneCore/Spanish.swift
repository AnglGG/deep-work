import Foundation

/// The few texts the app builds from numbers.
extension String { public var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
public enum Spanish {
    public static let weekdays = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]
    static let shortMonths = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
    static let months = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]

    public static func clock(minutes: Int) -> String { String(format: "%d:%02d", minutes / 60 % 24, minutes % 60) }
    public static func clock(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date); return clock(minutes: c.hour! * 60 + c.minute!)
    }
    /// «Mover a 17:00», «Mover a hoy 17:00» from another day, «Mover a mañana» (`whole`: «a mañana a las 10:00»).
    public static func move(_ block: Block, to: Date, now: Date, _ calendar: Calendar, whole: Bool = false) -> String {
        let today = calendar.isDate(to, inSameDayAs: now)
        if today, calendar.isDate(block.start, inSameDayAs: now) { return "Mover a " + clock(to, calendar) }
        return "Mover a " + (today ? "hoy" : "mañana") + (whole ? " a las " + clock(to, calendar) : today ? " " + clock(to, calendar) : "")
    }
    /// «Mañana a la misma hora», or the one it would have after the meeting that is there.
    public static func tomorrow(_ next: (same: Date, lands: Date), _ calendar: Calendar) -> String {
        next.lands == next.same ? "Mañana a la misma hora" : "Mañana a las " + clock(next.lands, calendar)
    }
    /// «1 h 15», «45 min».
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = Int((seconds / 60).rounded()), h = total / 60, m = total % 60
        return h > 0 ? "\(h) h" + (m > 0 ? " \(m)" : "") : "\(m) min"
    }
    /// For VoiceOver: «1 hora y 15 minutos».
    public static func spokenDuration(_ seconds: TimeInterval) -> String {
        let total = Int((seconds / 60).rounded()), h = total / 60, m = total % 60
        let hours = h == 1 ? "1 hora" : "\(h) horas", minutes = m == 1 ? "1 minuto" : "\(m) minutos"
        return h == 0 ? minutes : m == 0 ? hours : hours + " y " + minutes
    }
    public static func weekday(_ day: Day, _ calendar: Calendar) -> String { weekdays[day.weekday(calendar) - 1] }
    public static func shortMonth(_ day: Day) -> String { shortMonths[day.month - 1] }
    public static func title(_ day: Day, _ calendar: Calendar) -> String { "\(weekday(day, calendar).capitalized) \(day.day)" }
    public static func inDays(_ n: Int) -> String { n == 0 ? "hoy" : n == 1 ? "mañana" : "en \(n) días" }
    /// A task's date in its row: «del viernes» (overdue), «hoy», «mañana», «jueves», «4 ene».
    public static func due(_ day: Day, today: Day, _ calendar: Calendar) -> String {
        let left = day.days(since: today, calendar)
        switch left {
        case 0: return "hoy"
        case 1: return "mañana"
        case -1: return "de ayer"
        case 2..<7: return weekday(day, calendar)
        case -6 ..< -1: return "del " + weekday(day, calendar)
        default: return (left < 0 ? "del " : "") + "\(day.day) \(shortMonth(day))"
        }
    }
    /// Inside a sentence: «hoy», «mañana», «el viernes», «el 14 de marzo».
    public static func when(_ day: Day, today: Day, _ calendar: Calendar) -> String {
        let left = day.days(since: today, calendar)
        return left == 0 ? "hoy" : left == 1 ? "mañana" : (2...7).contains(left) ? "el " + weekday(day, calendar) : "el \(day.day) de \(months[day.month - 1])"
    }
    public static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Return in a field of several lines arrives as one more character, among what is written, pasted or corrected.
public enum ReturnKey {
    /// `ended`: what return closes, whole wherever the cursor was. `rest`: what stays in the field.
    public static func read(_ old: String, _ new: String) -> (ended: String?, rest: String) {
        guard new.contains("\n") else { return (nil, new) }
        let parts = new.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 2 {
            // It takes the place of the cursor, or of what was selected: all of it counts.
            if old.hasPrefix(parts[0]), old.hasSuffix(parts[1]), parts[0].count + parts[1].count <= old.count { return (old, "") }
            // Typing fast, the first letters of the next one may come with it.
            if parts[0] == old, parts[1].count < 4 { return (old, parts[1]) }
            // At the end, however much came with it (a word corrected, a slow phone): return always counts.
            if parts[1].isEmpty { return (parts[0], "") }
        }
        // Several lines pasted: one task, that waits for return.
        return (nil, new.split(separator: "\n").joined(separator: " "))
    }
}

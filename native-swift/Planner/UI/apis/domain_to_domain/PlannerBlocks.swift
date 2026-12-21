import AppKit

/// Which occurrences of a repeating block a change touches (BloqueGestos 6).
public enum PlannerScope: String, CaseIterable, Sendable {
    case this, following, all
    public var title: String { switch self { case .this: "Solo este"; case .following: "Este y los siguientes"; case .all: "Todos" } }
}

/// A block's repetition as Google writes it (one `RRULE:` line), with the Spanish wording of BloqueEditor.
/// Only what the editor offers: every N days/weeks/months/years, week days, the nth weekday of the month, and
/// an end (never, a date, a number of times). Other rules are kept as they are and described as «Personalizada».
public struct PlannerRepeat: Equatable, Sendable {
    public enum Frequency: String, CaseIterable, Sendable { case daily = "DAILY", weekly = "WEEKLY", monthly = "MONTHLY", yearly = "YEARLY" }
    public enum End: Equatable, Sendable { case never, until(Date), count(Int) }
    public var frequency: Frequency
    public var interval = 1
    /// 1 = Monday … 7 = Sunday (ISO), for weekly rules.
    public var weekdays: [Int] = []
    public var end: End = .never
    /// Monthly on the nth weekday («el tercer sábado»): n (−1 last) and ISO weekday.
    struct Nth: Equatable, Sendable { var n: Int, weekday: Int; init(_ n: Int, _ weekday: Int) { self.n = n; self.weekday = weekday } }
    var nth: Nth?

    public init(_ frequency: Frequency, interval: Int = 1, weekdays: [Int] = [], end: End = .never) {
        self.frequency = frequency; self.interval = interval; self.weekdays = weekdays; self.end = end
    }
    public static func == (a: PlannerRepeat, b: PlannerRepeat) -> Bool {
        a.frequency == b.frequency && a.interval == b.interval && a.weekdays == b.weekdays && a.nth == b.nth && a.end == b.end
    }

    static let codes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
    static let letters = ["L", "M", "X", "J", "V", "S", "D"]
    static let names = ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"]
    static let ordinals = [1: "primer", 2: "segundo", 3: "tercer", 4: "cuarto", -1: "último"]

    /// ISO weekday (1 = Monday) of `date`.
    public static func weekday(_ date: Date, _ calendar: Calendar) -> Int { (calendar.component(.weekday, from: date) + 5) % 7 + 1 }

    /// The rule lines of a recurrence («RRULE:…»), or nil when there is none or it says more than the editor shows.
    public init?(rules: [String]) {
        guard let line = rules.first(where: { $0.hasPrefix("RRULE:") }) else { return nil }
        var parts: [String: String] = [:]
        for part in line.dropFirst(6).split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init); if pair.count == 2 { parts[pair[0]] = pair[1] }
        }
        guard let frequency = parts["FREQ"].flatMap(Frequency.init(rawValue:)) else { return nil }
        self.init(frequency, interval: parts["INTERVAL"].flatMap(Int.init) ?? 1)
        if let days = parts["BYDAY"] {
            for code in days.split(separator: ",").map(String.init) {
                let letters = String(code.suffix(2)), number = Int(code.dropLast(2))
                guard let index = Self.codes.firstIndex(of: letters) else { return nil }
                if let number, frequency == .monthly { nth = Nth(number, index + 1) } else { weekdays.append(index + 1) }
            }
        }
        if let count = parts["COUNT"].flatMap(Int.init) { end = .count(count) }
        else if let until = parts["UNTIL"] {
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = until.count > 8 ? "yyyyMMdd'T'HHmmss'Z'" : "yyyyMMdd"
            guard let date = formatter.date(from: until) else { return nil }
            end = .until(date)
        }
        let known: Set<String> = ["FREQ", "INTERVAL", "BYDAY", "COUNT", "UNTIL", "WKST"]
        guard Set(parts.keys).isSubset(of: known) else { return nil }
    }
    /// One `RRULE:` line; UNTIL is the end of that day in UTC so the last day's occurrence stays.
    public var rules: [String] {
        var parts = ["FREQ=" + frequency.rawValue]
        if interval > 1 { parts.append("INTERVAL=\(interval)") }
        if let nth { parts.append("BYDAY=\(nth.n)\(Self.codes[nth.weekday - 1])") }
        else if !weekdays.isEmpty { parts.append("BYDAY=" + weekdays.sorted().map { Self.codes[$0 - 1] }.joined(separator: ",")) }
        switch end {
        case .never: break
        case let .count(count): parts.append("COUNT=\(count)")
        case let .until(date):
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            parts.append("UNTIL=" + formatter.string(from: date))
        }
        return ["RRULE:" + parts.joined(separator: ";")]
    }

    /// The five presets of the Repetición menu for a block starting at `start`, in menu order.
    public static func presets(_ start: Date, _ calendar: Calendar) -> [PlannerRepeat] {
        let day = weekday(start, calendar), week = (calendar.component(.day, from: start) - 1) / 7 + 1
        var monthly = PlannerRepeat(.monthly); monthly.nth = Nth(week > 4 ? -1 : week, day)
        return [PlannerRepeat(.daily), PlannerRepeat(.weekly, weekdays: [day]), monthly, PlannerRepeat(.yearly), PlannerRepeat(.weekly, weekdays: [1, 2, 3, 4, 5])]
    }

    /// «Cada semana el lunes», «Cada 2 semanas el sábado · 6 veces», «Cada día laborable (lunes a viernes)».
    public func describe(_ start: Date, _ calendar: Calendar) -> String {
        var text: String
        let every = interval > 1 ? "Cada \(interval) " : "Cada "
        switch frequency {
        case .daily: text = every + (interval > 1 ? "días" : "día")
        case .weekly:
            if weekdays.sorted() == [1, 2, 3, 4, 5] && interval == 1 { text = "Cada día laborable (lunes a viernes)" }
            else {
                let days = (weekdays.isEmpty ? [Self.weekday(start, calendar)] : weekdays.sorted()).map { Self.names[$0 - 1] }
                let list = days.count > 1 ? days.dropLast().joined(separator: ", ") + " y " + days.last! : days[0]
                text = every + (interval > 1 ? "semanas" : "semana") + " el " + list
            }
        case .monthly:
            let base = every + (interval > 1 ? "meses" : "mes")
            if let nth { text = base + " el \(Self.ordinals[nth.n] ?? "\(nth.n)º") " + Self.names[nth.weekday - 1] }
            else { text = base + " el día \(calendar.component(.day, from: start))" }
        case .yearly:
            text = every + (interval > 1 ? "años" : "año") + " el " + PlannerRepeat.dayMonth(start, calendar)
        }
        switch end {
        case .never: break
        case let .count(count): text += " · \(count) veces"
        case let .until(date): text += " · hasta el " + PlannerRepeat.dayMonth(date, calendar)
        }
        return text
    }
    static func dayMonth(_ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es_ES"); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "d 'de' MMMM"; return formatter.string(from: date)
    }

    /// The occurrences from `start` (at most `limit`), for «Último: sábado, 24 de enero».
    public func occurrences(from start: Date, _ calendar: Calendar, limit: Int = 500) -> [Date] {
        var result: [Date] = [], cursor = start, steps = 0
        let maximum: Int = { if case let .count(count) = end { return count }; return limit }()
        func accept(_ date: Date) -> Bool {
            if case let .until(until) = end, date > until { return false }
            result.append(date); return result.count < maximum
        }
        while steps < 5000 {
            steps += 1
            switch frequency {
            case .daily:
                if !accept(cursor) { return result }
                cursor = calendar.date(byAdding: .day, value: interval, to: cursor)!
            case .weekly:
                let days = weekdays.isEmpty ? [Self.weekday(start, calendar)] : weekdays.sorted()
                let monday = calendar.date(byAdding: .day, value: 1 - Self.weekday(cursor, calendar), to: cursor)!
                for day in days {
                    let date = calendar.date(byAdding: .day, value: day - 1, to: monday)!
                    if date >= start, !accept(date) { return result }
                }
                cursor = calendar.date(byAdding: .day, value: 7 * interval, to: monday)!
            case .monthly:
                var date = cursor
                if let nth {
                    var parts = calendar.dateComponents([.year, .month, .hour, .minute], from: cursor)
                    parts.weekday = nth.weekday % 7 + 1; parts.weekdayOrdinal = nth.n
                    date = calendar.date(from: parts) ?? cursor
                }
                if date >= start, !accept(date) { return result }
                cursor = calendar.date(byAdding: .month, value: interval, to: cursor)!
            case .yearly:
                if !accept(cursor) { return result }
                cursor = calendar.date(byAdding: .year, value: interval, to: cursor)!
            }
            if case .never = end, result.count >= limit { return result }
        }
        return result
    }
}

/// Everything BloquePopover shows for one block or event, already worded by the caller.
public struct PlannerBlockDetail: Equatable {
    public struct Guest: Equatable {
        public var initials: String, name: String, role: String
        /// «✓» accepted, «✕» declined, «?» pending or maybe.
        public var mark: String
        public var accepted: Bool
        public init(initials: String, name: String, role: String = "", mark: String, accepted: Bool) {
            self.initials = initials; self.name = name; self.role = role; self.mark = mark; self.accepted = accepted
        }
    }
    public struct Task: Equatable {
        public var id: String, title: String, subtitle: String
        public var logo: NSImage?
        /// «Añadir tareas al bloque» only: where the task is already planned, worded by the caller («En «Finanzas» · Hoy
        /// 16:00»); nil when it is in no other block. Such a choice shows only while searching, under «En otros bloques».
        public var elsewhere: String? = nil
        public init(id: String, title: String, subtitle: String, logo: NSImage?, elsewhere: String? = nil) {
            self.id = id; self.title = title; self.subtitle = subtitle; self.logo = logo; self.elsewhere = elsewhere
        }
    }
    public var id: String, title: String
    /// «Lunes, 10 de noviembre · 16:00 – 17:00».
    public var when: String
    /// «Cada semana el lunes».
    public var repeats: String?
    public var color: NSColor
    public var meetURL: String?
    /// «3 invitados» and «2 sí · 1 pendiente».
    public var guestsTitle: String?, guestsSummary: String?
    public var guests: [Guest]
    public var notes: String?
    public var task: Task?
    /// «Google · Personal» and «aviso 10 min antes».
    public var canRetryMove = false
    public var calendar: String, reminder: String?
    /// Own and writable: the event's fields (title, time, colour) and the pencil, duplicate and trash buttons.
    public var editable: Bool
    /// «Tareas del bloque» can be changed: «+ Añadir tarea», each row's «Sacar del bloque» (its «×», ⌫, menu item and
    /// VoiceOver action) and the empty list shown to add to. Follows `editable` unless set: the composition sets it for
    /// the running or worked block, whose event fields are read-only while its list is still Ángel's to change.
    public var listEditable: Bool {
        get { listEditableOverride ?? editable }
        set { listEditableOverride = newValue }
    }
    private var listEditableOverride: Bool?
    /// «Lo hecho»: the apps used in the block, longest first, and «25 de 60 min en TikTok/Instagram».
    public var done: [PlannerApp] = []
    public var doneSummary: String?
    /// «N distracciones en foco»: each distraction use in the block, with its app, hours and length.
    public var focusUses: [PlannerUse] = []
    /// «Tareas hechas»: the tasks noted as done in this block («+ Añadir» on own blocks).
    public var doneTasks: [Task] = []
    /// «Tareas del bloque»: the tasks worked on in parallel in it, each with Ángel's attention.
    public var blockTasks: [PlannerBlockTask] = []
    /// The block has begun: each task of the block can be closed (Completado, Parcial, No hecho).
    public var closable = false
    /// The block's session runs now (the composition sets it): each open row that is not the active task offers
    /// «Cambiar a esta tarea» (a click on its title, S on the focused row, its menu item and its VoiceOver action).
    public var running = false
    /// What switching to a row is called, in its menu item, help, VoiceOver action and hint: «Cambiar a esta tarea» by
    /// default; the composition passes «Reanudar y cambiar» while the session is paused (switching resumes it).
    public var switchTitle: String = "Cambiar a esta tarea"
    public init(id: String, title: String, when: String, repeats: String? = nil, color: NSColor, meetURL: String? = nil,
                guestsTitle: String? = nil, guestsSummary: String? = nil, guests: [Guest] = [], notes: String? = nil, task: Task? = nil,
                calendar: String, reminder: String? = nil, editable: Bool = true) {
        self.id = id; self.title = title; self.when = when; self.repeats = repeats; self.color = color; self.meetURL = meetURL
        self.guestsTitle = guestsTitle; self.guestsSummary = guestsSummary; self.guests = guests; self.notes = notes; self.task = task
        self.calendar = calendar; self.reminder = reminder; self.editable = editable
    }
}

/// A task picked in «Tareas hechas» and whether to complete it in its origin too.
public struct PlannerTaskPick: Equatable {
    public var id: String, complete: Bool
    public init(id: String, complete: Bool) { self.id = id; self.complete = complete }
}

/// The fields of BloqueEditor. The caller fills it from the event and turns the result back into a write.
public struct PlannerBlockDraft: Equatable {
    public struct CalendarChoice: Equatable {
        public var id: String, title: String, source: String
        public var color: NSColor
        public init(id: String, title: String, source: String, color: NSColor) { self.id = id; self.title = title; self.source = source; self.color = color }
    }
    public struct Guest: Equatable {
        public var email: String, name: String, note: String
        public init(email: String, name: String = "", note: String = "") { self.email = email; self.name = name; self.note = note }
    }
    /// Empty for a new block.
    public var id: String
    public var title: String, start: Date, end: Date, allDay: Bool
    /// Google's rule lines; empty: «No se repite».
    public var recurrence: [String]
    public var calendarID: String
    public var calendars: [CalendarChoice]
    /// «1»–«11»; empty: the calendar's colour.
    public var colorID: String
    public var meetURL: String, addMeet: Bool
    public var guests: [Guest]
    public var task: PlannerBlockDetail.Task?
    public var notes: String
    /// Deep work (focus: distraction is watched and told on the block) or a normal block (no focus, no distraction).
    public var deep: Bool
    /// Where the event happens (Google `location`).
    public var location: String
    /// Minutes before the start of its popup reminder; nil: none (a new block has no reminder, as before).
    public var reminderMinutes: Int?
    /// Where a new block is saved (Editores relajados): `google` (the calendar), `todoist` or `notion` (a task with its
    /// day and time). An existing block stays where it is.
    public var destination: String
    public init(id: String = "", title: String, start: Date, end: Date, allDay: Bool = false, recurrence: [String] = [], calendarID: String,
                calendars: [CalendarChoice], colorID: String = "", meetURL: String = "", addMeet: Bool = false, guests: [Guest] = [],
                task: PlannerBlockDetail.Task? = nil, notes: String = "", deep: Bool = true, location: String = "",
                reminderMinutes: Int? = nil, destination: String = "google") {
        self.id = id; self.title = title; self.start = start; self.end = end; self.allDay = allDay; self.recurrence = recurrence
        self.calendarID = calendarID; self.calendars = calendars; self.colorID = colorID; self.meetURL = meetURL; self.addMeet = addMeet
        self.guests = guests; self.task = task; self.notes = notes; self.deep = deep; self.location = location
        self.reminderMinutes = reminderMinutes; self.destination = destination
    }
    public var calendar: CalendarChoice? { calendars.first { $0.id == calendarID } }
}

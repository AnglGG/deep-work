import Foundation

/// Reads the Spanish ⌘K field. Dates resolve in `context.calendar`'s time zone.
///
/// Rules for the ambiguous cases:
/// - One weekday is a date («el viernes»: the next one, a week later if today is Friday; «este viernes» can be today).
///   Two or more weekdays, or «los/cada/todos los» before one, make a routine.
/// - «mañana» after «la», «esta» or «de» is the morning, not tomorrow, and stays in the title.
/// - A bare hour needs «a las» («a las 5»); with a colon («8:00») it does not. «de la tarde/noche» adds 12 h.
/// - A time without a date is today if it has not passed yet, otherwise tomorrow. «medianoche» or «12 de la noche»
///   ends the named day (today by default), so it is 00:00 of the following day.
/// - «#nombre» matches a project ignoring case, accents, spaces and hyphens, or by a unique prefix of 3+ letters.
///   An unknown or ambiguous one stays in the title.
/// - «/texto» or «buscar texto» only searches.
public enum CaptureParser {
    public static func parse(_ input: String, context: CaptureContext) -> CaptureParse {
        let text = input.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return CaptureParse(intent: .none, details: [], problem: nil, title: "") }
        let folded = fold(text)
        for prefix in ["/", "buscar "] where folded.hasPrefix(prefix) {
            let query = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            return CaptureParse(intent: query.isEmpty ? .none : .search(query), details: [.search], problem: nil, title: query)
        }
        if folded == "bloque" || folded.hasPrefix("bloque ") {
            return parseBlock(String(text.dropFirst(6)).trimmingCharacters(in: .whitespaces), context: context)
        }

        var scan = CaptureScan(text)
        var details: [(Int, CaptureDetail)] = []
        let calendar = context.calendar, today = calendar.startOfDay(for: context.now)

        var project: CaptureProject?
        for match in scan.matches(Patterns.project) {
            let name = scan.group(match, 1)!
            if let found = Self.project(name, context.projects) {
                if project == nil { project = found; scan.consume(match.range); details.append((match.range.location, .project(found))) }
            } else {
                details.append((match.range.location, .unknownProject(scan.original.substring(with: match.range(at: 1)))))
            }
        }

        var recurrence: RoutineRecurrence?
        if let (range, value) = Self.recurrence(scan) {
            recurrence = value; scan.consume(range); details.append((range.location, .recurrence(value)))
        }

        var day: Date?
        if let (range, value) = Self.date(scan, today: today, calendar: calendar) {
            day = value; scan.consume(range); details.append((range.location, .day(RoutineDays.key(value, calendar))))
        }

        var minutes: Int?, midnight = false
        if let (range, value, isMidnight) = Self.time(scan) {
            minutes = value; midnight = isMidnight; scan.consume(range)
            details.append((range.location, .time(String(format: "%02d:%02d", value / 60, value % 60))))
        }

        var duration: Int?
        if let (range, value) = Self.duration(scan) {
            duration = value; scan.consume(range); details.append((range.location, .duration(value, assumed: false)))
        }

        let title = scan.remainder
        var ordered = details.sorted { $0.0 < $1.0 }.map(\.1)
        if let recurrence {
            ordered.removeAll { if case .project = $0 { return true }; return false }
            guard !title.isEmpty else { return CaptureParse(intent: .none, details: ordered, problem: "Falta el nombre de la rutina", title: title) }
            guard let minutes else {
                return CaptureParse(intent: .none, details: ordered, problem: "Falta la hora de la rutina, por ejemplo 8:00", title: title)
            }
            if duration == nil { ordered.append(.duration(30, assumed: true)) }
            let draft = RoutineDraft(title: title, recurrence: recurrence, startMinutes: minutes, durationMinutes: duration ?? 30,
                                     firstDay: RoutineDays.key(day ?? today, calendar))
            return CaptureParse(intent: .createRoutine(draft), details: ordered, problem: nil, title: title)
        }
        guard !title.isEmpty else { return CaptureParse(intent: .none, details: ordered, problem: "Falta el título de la tarea", title: title) }
        if midnight {
            // «a medianoche» ends the named day (today by default): it is 00:00 of the next one.
            day = calendar.date(byAdding: .day, value: 1, to: day ?? today)!
            ordered.removeAll { if case .day = $0 { return true }; return false }
            ordered.insert(.day(RoutineDays.key(day!, calendar)), at: 0)
        } else if let minutes, day == nil {
            let now = calendar.component(.hour, from: context.now) * 60 + calendar.component(.minute, from: context.now)
            day = minutes < now ? calendar.date(byAdding: .day, value: 1, to: today)! : today
            ordered.insert(.day(RoutineDays.key(day!, calendar)), at: 0)
        }
        let task = CaptureTask(title: title, project: project, destination: project?.destination ?? context.defaultDestination,
                               day: day.map { RoutineDays.key($0, calendar) },
                               time: minutes.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) }, durationMinutes: duration)
        return CaptureParse(intent: .createTask(task), details: ordered, problem: nil, title: title)
    }

    /// The projects a «#texto» being typed at the end of `input` may become, best first (all of them for a bare «#»);
    /// nil when the text does not end in one, or when it already names one project exactly («#budgy»: ⏎ creates).
    public static func projectSuggestions(_ input: String, projects: [CaptureProject]) -> [CaptureProject]? {
        let text = input.precomposedStringWithCanonicalMapping
        let range = NSRange(location: 0, length: (text as NSString).length)
        guard let match = Patterns.typingProject.firstMatch(in: text, range: range) else { return nil }
        let wanted = projectKey((text as NSString).substring(with: match.range(at: 1)))
        if wanted.isEmpty { return projects }
        if projects.contains(where: { projectKey($0.name) == wanted }) { return nil }
        let starts = projects.filter { projectKey($0.name).hasPrefix(wanted) }
        let contains = projects.filter { !projectKey($0.name).hasPrefix(wanted) && projectKey($0.name).contains(wanted) }
        return starts + contains
    }

    static func projectKey(_ value: String) -> String { fold(value).filter { $0.isLetter || $0.isNumber } }

    static func project(_ name: String, _ projects: [CaptureProject]) -> CaptureProject? {
        func key(_ value: String) -> String { projectKey(value) }
        let wanted = key(name)
        let exact = projects.filter { key($0.name) == wanted }
        if !exact.isEmpty { return exact.count == 1 ? exact[0] : nil }
        let prefixed = projects.filter { key($0.name).hasPrefix(wanted) }
        return wanted.count >= 3 && prefixed.count == 1 ? prefixed[0] : nil
    }

    static func recurrence(_ scan: CaptureScan) -> (NSRange, RoutineRecurrence)? {
        if let match = scan.matches(Patterns.daily).first { return (match.range, .daily) }
        if let match = scan.matches(Patterns.everyDays).first {
            let n = Patterns.number(scan.group(match, 1)!)
            if n >= 1 && n <= 365 { return (match.range, n == 1 ? .daily : .everyDays(n)) }
        }
        if let match = scan.matches(Patterns.workweek).first { return (match.range, .weekdays([1, 2, 3, 4, 5])) }
        if let match = scan.matches(Patterns.weekend).first { return (match.range, .weekdays([6, 7])) }
        for match in scan.matches(Patterns.weekdayList) {
            let list = scan.group(match, 2)!
            let days = Patterns.weekday.matches(in: list, range: NSRange(location: 0, length: (list as NSString).length))
                .map { Patterns.isoWeekday((list as NSString).substring(with: $0.range)) }
            if scan.group(match, 1) != nil || Set(days).count >= 2 { return (match.range, .weekdays(Set(days))) }
        }
        return nil
    }

    static func date(_ scan: CaptureScan, today: Date, calendar: Calendar) -> (NSRange, Date)? {
        func add(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: today)! }
        if let match = scan.matches(Patterns.dayAfterTomorrow).first { return (match.range, add(2)) }
        if let match = scan.matches(Patterns.tomorrow).first { return (match.range, add(1)) }
        if let match = scan.matches(Patterns.today).first { return (match.range, today) }
        if let match = scan.matches(Patterns.singleWeekday).first {
            let target = Patterns.isoWeekday(scan.group(match, 2)!), current = RoutineDays.isoWeekday(today, calendar)
            var offset = (target - current + 7) % 7
            if offset == 0 && scan.group(match, 1) != "este " { offset = 7 }
            return (match.range, add(offset))
        }
        for (regex, named) in [(Patterns.numericDate, false), (Patterns.namedDate, true)] {
            for match in scan.matches(regex) {
                let dayNumber = Int(scan.group(match, 1)!)!
                let month = named ? Patterns.months[scan.group(match, 2)!]! : Int(scan.group(match, 2)!)!
                var year = scan.group(match, 3).flatMap { Int($0) }
                if let short = year, short < 100 { year = 2000 + short }
                func resolve(_ year: Int) -> Date? {
                    guard let date = calendar.date(from: DateComponents(year: year, month: month, day: dayNumber)),
                          calendar.component(.day, from: date) == dayNumber, calendar.component(.month, from: date) == month else { return nil }
                    return calendar.startOfDay(for: date)
                }
                let currentYear = calendar.component(.year, from: today)
                if let year { if let date = resolve(year) { return (match.range, date) }; continue }
                if let date = resolve(currentYear) { return (match.range, date < today ? (resolve(currentYear + 1) ?? date) : date) }
            }
        }
        return nil
    }

    /// Minutes after midnight and whether it was said as midnight.
    static func time(_ scan: CaptureScan) -> (NSRange, Int, Bool)? {
        for (regex, clock) in [(Patterns.clock, true), (Patterns.hour, false)] {
            for match in scan.matches(regex) {
                var hour = Int(scan.group(match, 1)!)!
                var minute = clock ? Int(scan.group(match, 2)!)! : 0
                if !clock, let fraction = scan.group(match, 2) { minute = fraction == "media" ? 30 : 15 }
                let part = scan.group(match, 3)
                if part == "tarde" || part == "noche" { if hour < 12 { hour += 12 } else if hour == 12 && part == "noche" { hour = 0 } }
                guard hour < 24, minute < 60 else { continue }
                return (match.range, hour * 60 + minute, hour == 0 && minute == 0 && part == "noche")
            }
        }
        if let match = scan.matches(Patterns.midnight).first { return (match.range, 0, true) }
        if let match = scan.matches(Patterns.noon).first { return (match.range, 12 * 60, false) }
        return nil
    }

    static func duration(_ scan: CaptureScan) -> (NSRange, Int)? {
        func number(_ text: String) -> Double { text == "una" ? 1 : Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        var found: (NSRange, Int)?
        if let match = scan.matches(Patterns.hoursMinutes).first {
            found = (match.range, Int(number(scan.group(match, 1)!)) * 60 + Int(number(scan.group(match, 2)!)))
        } else if let match = scan.matches(Patterns.hoursAndHalf).first {
            found = (match.range, Int(number(scan.group(match, 1)!)) * 60 + 30)
        } else if let match = scan.matches(Patterns.hours).first {
            found = (match.range, Int((number(scan.group(match, 1)!) * 60).rounded()))
        } else if let match = scan.matches(Patterns.minutes).first {
            found = (match.range, Int(scan.group(match, 1)!)!)
        } else if let match = scan.matches(Patterns.halfHour).first {
            found = (match.range, 30)
        }
        guard let found, (1...1440).contains(found.1) else { return nil }
        return found
    }

    /// Parses «bloque <título> [día] [HH:mm-HH:mm | hora] [duración] [todo el día]».
    private static func parseBlock(_ body: String, context: CaptureContext) -> CaptureParse {
        let calendar = context.calendar, today = calendar.startOfDay(for: context.now)
        if body.isEmpty {
            return CaptureParse(intent: .none, details: [.block], problem: "Falta el título del bloque", title: "")
        }
        var scan = CaptureScan(body)
        var details: [(Int, CaptureDetail)] = [(-1, .block)]

        var allDay = false
        if let match = scan.matches(Patterns.allDay).first {
            allDay = true; scan.consume(match.range); details.append((match.range.location, .allDay))
        }

        var day: Date?
        if let (range, value) = Self.date(scan, today: today, calendar: calendar) {
            day = value; scan.consume(range); details.append((range.location, .day(RoutineDays.key(value, calendar))))
        }

        var minutes: Int?, duration: Int?, midnight = false
        if !allDay, let match = scan.matches(Patterns.clockRange).first {
            let h1 = Int(scan.group(match, 1)!) ?? 0, m1 = Int(scan.group(match, 2)!) ?? 0
            let h2 = Int(scan.group(match, 3)!) ?? 0, m2 = Int(scan.group(match, 4)!) ?? 0
            if h1 < 24 && m1 < 60 && h2 <= 24 && m2 < 60 && (h2 < 24 || m2 == 0) {
                let startMin = h1 * 60 + m1, endMin = h2 * 60 + m2
                let span = endMin > startMin ? endMin - startMin : (24 * 60 - startMin + endMin)
                if (5...720).contains(span) {
                    minutes = startMin; duration = span; scan.consume(match.range)
                    details.append((match.range.location, .time(String(format: "%02d:%02d", h1, m1))))
                    details.append((match.range.location + 1, .duration(span, assumed: false)))
                }
            }
        }
        if !allDay, minutes == nil, let (range, value, isMidnight) = Self.time(scan) {
            minutes = value; midnight = isMidnight; scan.consume(range)
            details.append((range.location, .time(String(format: "%02d:%02d", value / 60, value % 60))))
        }
        if !allDay, duration == nil, let (range, value) = Self.duration(scan) {
            duration = value; scan.consume(range); details.append((range.location, .duration(value, assumed: false)))
        }

        let title = scan.remainder
        var ordered = details.sorted { $0.0 < $1.0 }.map(\.1)
        guard !title.isEmpty else {
            return CaptureParse(intent: .none, details: ordered, problem: "Falta el título del bloque", title: "")
        }
        if midnight {
            day = calendar.date(byAdding: .day, value: 1, to: day ?? today)!
            ordered.removeAll { if case .day = $0 { return true }; return false }
            ordered.insert(.day(RoutineDays.key(day!, calendar)), at: 1)
        } else if let minutes, day == nil {
            let nowMin = calendar.component(.hour, from: context.now) * 60 + calendar.component(.minute, from: context.now)
            day = minutes < nowMin ? calendar.date(byAdding: .day, value: 1, to: today)! : today
            ordered.insert(.day(RoutineDays.key(day!, calendar)), at: 1)
        }
        if !allDay && duration == nil { ordered.append(.duration(60, assumed: true)) }
        let block = CaptureBlock(
            title: title,
            day: day.map { RoutineDays.key($0, calendar) },
            time: allDay ? nil : minutes.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) },
            durationMinutes: allDay ? 24 * 60 : (duration ?? 60),
            allDay: allDay
        )
        return CaptureParse(intent: .createBlock(block), details: ordered, problem: nil, title: title)
    }
}

/// Patterns run on folded text (lowercase, no accents).
enum Patterns {
    static let days = "lunes|martes|miercoles|jueves|viernes|sabados?|domingos?"
    static let months = ["enero": 1, "febrero": 2, "marzo": 3, "abril": 4, "mayo": 5, "junio": 6, "julio": 7, "agosto": 8,
                         "septiembre": 9, "setiembre": 9, "octubre": 10, "noviembre": 11, "diciembre": 12]
    static let monthPattern = "enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|setiembre|octubre|noviembre|diciembre"
    static let end = "(?![\\p{L}\\p{N}])"
    static let start = "(?<![\\p{L}\\p{N}#/:])"

    static let project = NSRegularExpression("(?<![\\p{L}\\p{N}])#([\\p{L}\\p{N}_-]+)")
    /// A «#» being typed: the last word of the text, without a space after it.
    static let typingProject = NSRegularExpression("(?<![\\p{L}\\p{N}#])#([\\p{L}\\p{N}_-]*)$")
    static let daily = NSRegularExpression(start + "(?:cada dia|todos los dias|a diario|diariamente)" + end)
    static let everyDays = NSRegularExpression(start + "cada (\\d{1,3}|dos|tres|cuatro|cinco|seis|siete) dias" + end)
    static let workweek = NSRegularExpression(start + "(?:entre semana|de lunes a viernes|(?:los )?dias laborables)" + end)
    static let weekend = NSRegularExpression(start + "(?:los |cada |todos los )?fines? de semana" + end)
    static let weekdayList = NSRegularExpression(start + "(todos los |los |cada )?((?:\(days))(?:\\s*(?:,|y)\\s*(?:el |los )?(?:\(days)))*)" + end)
    static let weekday = NSRegularExpression(days)

    static let dayAfterTomorrow = NSRegularExpression(start + "(?:para |desde )?pasado manana" + end)
    static let tomorrow = NSRegularExpression("(?<!\\bla |\\besta |\\bde )" + start + "(?:para |desde )?manana" + end)
    static let today = NSRegularExpression(start + "(?:para |desde )?hoy" + end)
    static let singleWeekday = NSRegularExpression(start + "(?:para |desde )?(el proximo |este |el |proximo )?(lunes|martes|miercoles|jueves|viernes|sabado|domingo)(?: que viene)?" + end)
    static let numericDate = NSRegularExpression(start + "(?:para |desde )?(?:el )?(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?" + end + "(?!/)")
    static let namedDate = NSRegularExpression(start + "(?:para |desde )?(?:el )?(\\d{1,2}) de (\(monthPattern))(?: de (\\d{4}))?" + end)

    static let clockRange = NSRegularExpression(start + "(?:de |a las )?(\\d{1,2}):(\\d{2})\\s*(?:-|–|a)\\s*(\\d{1,2}):(\\d{2})" + end)
    static let allDay = NSRegularExpression(start + "todo el dia" + end)
    static let clock = NSRegularExpression(start + "(?:a las |a la |sobre las |sobre la )?(\\d{1,2}):(\\d{2})(?!\\d)(?:\\s*h" + end + ")?(?:\\s+de la (manana|tarde|noche))?" + end)
    static let hour = NSRegularExpression(start + "(?:a las|a la|sobre las|sobre la) (\\d{1,2})(?![\\d:/])(?:\\s*y\\s*(media|cuarto))?(?:\\s+de la (manana|tarde|noche)|\\s+en punto)?" + end)
    static let midnight = NSRegularExpression(start + "(?:a )?(?:la )?medianoche" + end)
    static let noon = NSRegularExpression(start + "(?:a |al )?mediodia" + end)

    static let hoursMinutes = NSRegularExpression(start + "(?:durante )?(\\d{1,2}|una)\\s*(?:h|horas?)\\s*(?:y\\s*)?(\\d{1,2})(?:\\s*(?:min|mins|minutos?))?" + end)
    static let hoursAndHalf = NSRegularExpression(start + "(?:durante )?(\\d{1,2}|una)\\s*(?:h|horas?)\\s*y\\s*media" + end)
    static let hours = NSRegularExpression(start + "(?:durante )?(\\d{1,2}(?:[.,]\\d{1,2})?|una)\\s*(?:h|horas?)" + end)
    static let minutes = NSRegularExpression(start + "(?:durante )?(\\d{1,4})\\s*(?:min|mins|minutos?)" + end)
    static let halfHour = NSRegularExpression(start + "(?:durante )?media hora" + end)

    static func number(_ text: String) -> Int {
        ["dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7][text] ?? Int(text) ?? 0
    }

    static func isoWeekday(_ name: String) -> Int {
        ["lunes": 1, "martes": 2, "miercoles": 3, "jueves": 4, "viernes": 5, "sabado": 6, "domingo": 7][name.hasSuffix("os") ? String(name.dropLast()) : name]!
    }
}

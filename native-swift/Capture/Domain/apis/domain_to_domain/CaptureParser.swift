import Foundation

/// Reads the one field of ⌥Space and ⌘K, in Spanish. Dates resolve in `context.calendar`'s time zone.
///
/// Where it goes: with an hour, a calendar block; with a day, a task with its date; a birthday with its day, a yearly
/// reminder; with neither, a task. What is not clear is not guessed: it stays written in the title.
/// - One weekday is a date («el viernes»: the next one, a week later if today is Friday; «este viernes» can be today).
///   With its number both must agree («el viernes 25»). Two dates, or two hours, are not read.
/// - A date that belongs to a name is not one: «la reunión del lunes», «llamar a Domingo», «Viernes Santo», «calle 2 de
///   mayo», «1/2 kilo», «24/7», anything between quotes, a year already gone.
/// - «mañana» after «la», «esta» or «de» is the morning, not tomorrow.
/// - A bare hour needs «a las» («a las 5»); with a colon («8:00») it does not. Said with «a las» and nothing else, 1 to 7
///   are in the afternoon («a las 5» = 17:00, «a las 05:00» = 5:00). «invitar a las 5 personas» is not an hour.
/// - A time without a date is today if it has not passed yet, otherwise tomorrow. «medianoche» or «12 de la noche»
///   ends the named day (today by default), so it is 00:00 of the following day.
/// - A repetition («cada día», «los lunes y miércoles») makes a task that comes back, from its date or its first day on. With an hour, or where
///   its list cannot repeat, it stays as text.
/// - How long («30 min») is a block's; a task keeps it written in its title.
/// - «#nombre» matches a project ignoring case, accents, spaces and hyphens, or by a unique prefix of 3+ letters.
///   An unknown or ambiguous one stays in the title.
/// - «/texto» only searches.
public enum CaptureParser {
    /// `project`: the one chosen in the panel, used when the text names none.
    public static func parse(_ raw: String, context: CaptureContext, project chosen: CaptureProject? = nil) -> CaptureParse {
        let input = CaptureInput(raw)
        if input.text.isEmpty { return CaptureParse(intent: .none) }
        if input.text.hasPrefix("/") {
            let query = String(input.text.dropFirst()).trimmingCharacters(in: .whitespaces)
            return CaptureParse(intent: query.isEmpty ? .none : .search(query))
        }
        var scan = CaptureScan(input.text)
        let project = takeProject(&scan, context)
        let owner = project ?? chosen, destination = owner?.destination ?? context.defaultDestination
        let when = When(scan, context: context, destination: destination)
        scan = when.scan

        var title = scan.remainder
        func result(_ intent: CaptureIntent, _ notice: String?) -> CaptureParse {
            CaptureParse(intent: intent, project: project, understood: scan.understood.map(input.original), notice: notice)
        }
        guard !title.isEmpty else { return result(.none, "Falta el título") }
        func key(_ day: Date) -> String { RoutineDays.key(day, context.calendar) }
        if let minutes = when.minutes {
            let day = Self.day(when.day, minutes: minutes, midnight: when.midnight, context: context)
            return result(.createBlock(CaptureBlock(title: title, day: key(day), time: clock(minutes), durationMinutes: when.duration ?? 60)),
                          project == nil ? when.notice : "Un bloque no lleva proyecto")
        }
        if when.birthday, context.birthdays, let day = when.day {
            if fold(title).hasSuffix(" es") { title = String(title.dropLast(3)) }
            return result(.createBirthday(CaptureBirthday(title: title, day: key(day))), nil)
        }
        let birthdayNotice = !when.birthday ? nil : when.day == nil ? "Di qué día es y te lo recordaré cada año" : "Sin acceso a Recordatorios no se repetirá cada año"
        return result(.createTask(CaptureTask(title: title, project: owner, destination: destination, day: when.day.map(key), repeats: when.repeats)),
                      when.notice ?? birthdayNotice)
    }

    /// What a text says when its hour comes apart from it: its name, the day if it names one, and how long only if it says so.
    /// nil: the text has its own hour, or no name.
    public static func timed(_ raw: String, context: CaptureContext) -> (title: String, day: String?, durationMinutes: Int?)? {
        var scan = CaptureScan(CaptureInput(raw).text)
        let project = takeProject(&scan, context)
        let when = When(scan, context: context, destination: project?.destination ?? context.defaultDestination, timed: true), title = when.scan.remainder
        return when.minutes != nil || title.isEmpty ? nil : (title, when.day.map { RoutineDays.key($0, context.calendar) }, when.duration)
    }
    private static func takeProject(_ scan: inout CaptureScan, _ context: CaptureContext) -> CaptureProject? {
        let read = scan
        guard let (range, found) = read.matches(Patterns.project).lazy.compactMap({ match in
            Self.project(read.group(match, 1)!, context.projects).map { (match.range, $0) } }).first else { return nil }
        scan.consume(range)
        return found
    }

    /// The day, hour and duration of a text, with `scan` holding only what is really used: what turns out to be
    /// ambiguous, or its destination cannot keep, is not taken and `notice` says so.
    private struct When {
        var scan: CaptureScan
        var day: Date?, minutes: Int?, duration: Int?, midnight = false, birthday = false, repeats: String?, notice: String?

        /// `timed`: its hour is known apart, so it is a block's text.
        init(_ start: CaptureScan, context: CaptureContext, destination: CaptureDestination, timed: Bool = false) {
            scan = start
            let stays = "se queda en el título", calendar = context.calendar, today = calendar.startOfDay(for: context.now)
            birthday = Patterns.birthday.firstMatch(in: start.folded as String, range: NSRange(location: 0, length: start.folded.length)) != nil
            var fits: (Date) -> Date? = { $0 }
            if !birthday, CaptureParser.repeats(start) {
                guard let rule = CaptureParser.rule(scan) else { notice = "No queda claro cada cuánto se repite: " + stays; return }
                guard destination.repeats, !timed else { notice = timed ? "Un bloque no se repite: " + stays : "\(destination.label) no guarda repeticiones: " + stays; return }
                scan.consume(rule.range); repeats = rule.text
                // The day it begins is one of its own, also from a date he says: «cada lunes desde el viernes».
                fits = { from in (0..<400).lazy.compactMap { calendar.date(byAdding: .day, value: $0, to: from) }.first { (rule.days.isEmpty || rule.days.contains(RoutineDays.isoWeekday($0, calendar))) && (rule.monthDay == nil || rule.monthDay == calendar.component(.day, from: $0)) } }
                if CaptureParser.range(scan) != nil || CaptureParser.time(scan) != nil { scan = start; repeats = nil; notice = "Con hora no se repite: " + stays; return }
            }
            switch CaptureParser.date(scan, today: today, calendar: calendar, birthday: birthday) {
            case let .found(range, value):
                scan.consume(range)
                guard case .none = CaptureParser.date(scan, today: today, calendar: calendar, birthday: birthday, second: true) else {
                    scan = start; repeats = nil; notice = "Hay más de una fecha: " + stays; return
                }
                day = value
            case let .said(value): day = value
            case let .unclear(reason): scan = start; repeats = nil; notice = reason + ": " + stays; return
            case .none: break
            }
            if repeats != nil { day = fits(day ?? today); return }
            if let (range, from, span) = CaptureParser.range(scan) { minutes = from; duration = span; scan.consume(range) }
            else if let (ranges, value, isMidnight) = CaptureParser.time(scan) { minutes = value; midnight = isMidnight; ranges.forEach { scan.consume($0) } }
            if minutes != nil, CaptureParser.time(scan) != nil {
                scan = start; day = nil; minutes = nil; duration = nil; midnight = false
                notice = "Hay más de una hora: " + stays; return
            }
            // A task's date stays written when its origin has nowhere to keep it.
            if day != nil, minutes == nil, !timed, !(birthday && context.birthdays), !destination.keepsDates {
                scan = start; day = nil; notice = "\(destination.label) no guarda fechas: " + stays
            }
            // How long only means something on a block: without an hour «30 min» is part of the title.
            if duration == nil, minutes != nil || timed, let (range, value) = CaptureParser.duration(scan) {
                duration = value; scan.consume(range)
            }
        }
    }

    private static func clock(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }

    /// The day an hour falls on: the named one, else today if it has not passed, else tomorrow; «medianoche» ends its day.
    static func day(_ named: Date?, minutes: Int, midnight: Bool, context: CaptureContext) -> Date {
        let calendar = context.calendar, today = calendar.startOfDay(for: context.now)
        let next = { (date: Date) in calendar.date(byAdding: .day, value: 1, to: date)! }
        if midnight { return next(named ?? today) }
        if let named { return named }
        let now = calendar.component(.hour, from: context.now) * 60 + calendar.component(.minute, from: context.now)
        return minutes < now ? next(today) : today
    }

    /// The projects a «#texto» being typed at the end of `input` may become, best first (all of them for a bare «#»);
    /// nil when the text does not end in one, or when it already names one project exactly («#bazar»: ⏎ creates).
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

    /// How often, and the words that say it; `monthDay`: «el día 5 de cada mes». nil: it repeats, but «lunes y miércoles» or «fin de semana» alone may be two days, or one,
    /// and «la reunión de los lunes» or «el primer lunes de cada mes» is something else.
    static func rule(_ scan: CaptureScan) -> (range: NSRange, text: String, days: [Int], monthDay: Int?)? {
        func rule(_ range: NSRange, _ every: String, _ interval: Int = 1, _ days: [Int] = [], monthDay: Int? = nil) -> (NSRange, String, [Int], Int?)? {
            // «mirar si abre los domingos»: what somebody else does.
            let before = scan.folded.substring(to: range.location).split { !$0.isLetter && !$0.isNumber }
            guard !referring.contains(scan.word(before: range)), !before.contains("si"), !before.contains("que") else { return nil }
            let codes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
            return (range, "FREQ=" + every + (interval == 1 ? "" : ";INTERVAL=\(interval)") + (days.isEmpty ? "" : ";BYDAY=" + days.map { codes[$0 - 1] }.joined(separator: ",")), days, monthDay)
        }
        if let match = scan.matches(Patterns.everyMonthDay).first, let day = (scan.group(match, 1) ?? scan.group(match, 2)).flatMap({ Int($0) }) { return (1...31).contains(day) ? rule(match.range, "MONTHLY", monthDay: day) : nil }
        if let match = scan.matches(Patterns.workdays).first { return rule(match.range, "WEEKLY", 1, [1, 2, 3, 4, 5]) }
        if let match = scan.matches(Patterns.weekends).first { return rule(match.range, "WEEKLY", 1, [6, 7]) }
        if let match = scan.matches(Patterns.everyDay).first { return rule(match.range, "DAILY") }
        if let match = scan.matches(Patterns.everySome).first {
            let count = scan.group(match, 1).map(Patterns.number) ?? 1, unit = scan.group(match, 2) ?? scan.group(match, 3)!
            guard (1...366).contains(count) else { return nil }
            return rule(match.range, unit.hasPrefix("d") ? "DAILY" : unit.hasPrefix("s") ? "WEEKLY" : unit.hasPrefix("m") ? "MONTHLY" : "YEARLY", count)
        }
        if let match = scan.matches(Patterns.weekdayList).first(where: { scan.group($0, 1) != nil }) {
            let list = scan.group(match, 2)!, days = Patterns.weekday.matches(in: list, range: NSRange(location: 0, length: (list as NSString).length)).map { Patterns.isoWeekday((list as NSString).substring(with: $0.range)) }
            return rule(match.range, "WEEKLY", 1, Array(Set(days)).sorted())
        }
        return nil
    }

    /// «cada día», «entre semana», «los viernes», «lunes y miércoles».
    static func repeats(_ scan: CaptureScan) -> Bool {
        !scan.matches(Patterns.repetition).isEmpty || scan.matches(Patterns.weekdayList).contains { match in
            let list = scan.group(match, 2)!
            return scan.group(match, 1) != nil || Patterns.weekday.numberOfMatches(in: list, range: NSRange(location: 0, length: (list as NSString).length)) > 1
        }
    }

    enum DateReading {
        case none
        case found(NSRange, Date)
        /// A date that stays written: «caduca en marzo» says a month, and a day would be more than he said.
        case said(Date)
        /// It names a day that does not exist or does not agree: nothing is read, and it says why.
        case unclear(String)
    }

    /// Words before a date that make it part of a name or a reference («la reunión del lunes», «calle 2 de mayo»).
    static let referring: Set<String> = ["de", "del", "a", "al", "con", "por", "y", "o", "e", "u", "ni", "sin", "hasta", "los", "las", "san", "don", "dona",
                                         "calle", "plaza", "avenida", "paseo", "metro", "parque", "una", "toda", "media", "cada", "buena"]
    /// Words before «3/4» that make it a part or a score.
    static let counting: Set<String> = ["parte", "pagina", "paginas", "capitulo", "ejercicio", "apartado", "fase", "tema", "nota", "punto", "version", "unos", "unas"]

    /// `second`: looks for another date after one was read, also behind «o» («el lunes o el martes»).
    static func date(_ scan: CaptureScan, today: Date, calendar: Calendar, birthday: Bool, second: Bool = false) -> DateReading {
        func add(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: today)! }
        func matches(_ regex: NSRegularExpression) -> [NSTextCheckingResult] {
            scan.matches(regex).filter { match in
                let word = scan.word(before: match.range)
                return !referring.contains(word) || second && ["o", "u", "y", "e"].contains(word)
            }
        }
        func exact(_ year: Int, _ month: Int, _ day: Int) -> Date? {
            guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
                  calendar.component(.day, from: date) == day, calendar.component(.month, from: date) == month else { return nil }
            return calendar.startOfDay(for: date)
        }
        /// The day asked for, or its next one without a year (29 February waits for its leap year). A birthday's year is
        /// the one of birth. nil: it does not exist, or it is past.
        func resolve(_ day: Int, _ month: Int, _ yearText: String?) -> Date? {
            var year = yearText.flatMap { Int($0) }
            if let short = year, short < 100 { year = 2000 + short }
            if let year, !birthday { return exact(year, month, day).flatMap { $0 < today ? nil : $0 } }
            let current = calendar.component(.year, from: today)
            return (current...current + 8).lazy.compactMap { exact($0, month, day) }.first { $0 >= today }
        }
        if let match = matches(Patterns.dayAfterTomorrow).first { return .found(match.range, add(2)) }
        if let match = matches(Patterns.inDays).first {
            let n = Patterns.number(scan.group(match, 1)!)
            if n > 0 { return .found(match.range, add(scan.group(match, 2)!.hasPrefix("s") ? n * 7 : n)) }
        }
        let weekdayNow = RoutineDays.isoWeekday(today, calendar)
        if let match = matches(Patterns.weekdayNextWeek).first {
            return .found(match.range, add(7 - weekdayNow + Patterns.isoWeekday(scan.group(match, 1)!)))
        }
        // «el viernes 25», «el viernes 25 de diciembre», «viernes 25/12»: the weekday and the day must agree.
        for match in matches(Patterns.weekdayDate) {
            let weekday = Patterns.isoWeekday(scan.group(match, 1)!), day = Int(scan.group(match, 2)!)!
            let month = scan.group(match, 3).flatMap { Patterns.months[$0] } ?? scan.group(match, 4).flatMap { Int($0) }
            // «el viernes 3 llamadas»: a count, not the day.
            if month == nil, scan.startsNoun(after: match.range) { continue }
            let date: Date?
            if let month { date = resolve(day, month, scan.group(match, 5)) }
            else {
                date = (0...2).lazy.compactMap { ahead -> Date? in
                    let first = calendar.date(byAdding: .month, value: ahead, to: calendar.date(from: calendar.dateComponents([.year, .month], from: today))!)!
                    let c = calendar.dateComponents([.year, .month], from: first)
                    return exact(c.year!, c.month!, day)
                }.first { $0 >= today }
            }
            guard let date, RoutineDays.isoWeekday(date, calendar) == weekday else {
                let name = ["", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"][weekday]
                return .unclear("El \(day) no cae en \(name)")
            }
            return .found(match.range, date)
        }
        if let match = matches(Patterns.tomorrow).first { return .found(match.range, add(1)) }
        if let match = matches(Patterns.today).first { return .found(match.range, today) }
        if let match = matches(Patterns.singleWeekday).first {
            let target = Patterns.isoWeekday(scan.group(match, 2)!)
            var offset = (target - weekdayNow + 7) % 7
            if offset == 0 && scan.group(match, 1) != "este " { offset = 7 }
            return .found(match.range, add(offset))
        }
        for match in matches(Patterns.numericDate) {
            let day = Int(scan.group(match, 1)!)!, month = Int(scan.group(match, 2)!)!, said = scan.folded.substring(with: match.range)
            // «1/2 kilo», «3/4», «24/7», «parte 2/3»: a fraction or a score unless «el» or «para» says it is a day.
            if said.first?.isNumber == true, scan.group(match, 3) == nil,
               (month <= 4 && day < month) || said == "24/7" || counting.contains(scan.word(before: match.range)) { continue }
            if (1...12).contains(month), let date = resolve(day, month, scan.group(match, 3)) { return .found(match.range, date) }
        }
        for match in matches(Patterns.namedDate) {
            if let date = resolve(Int(scan.group(match, 1)!)!, Patterns.months[scan.group(match, 2)!]!, scan.group(match, 3)) { return .found(match.range, date) }
        }
        for match in matches(Patterns.dayOfMonth) {
            let day = Int(scan.group(match, 1)!)!, c = calendar.dateComponents([.year, .month], from: today)
            for ahead in 0...2 {
                let month = c.month! + ahead
                if let date = exact(c.year! + (month - 1) / 12, (month - 1) % 12 + 1, day), date >= today { return .found(match.range, date) }
            }
        }
        // What runs out some day of a month may do it on the first; of this one, before it ends.
        if !second, !scan.matches(Patterns.runsOut).isEmpty, let match = matches(Patterns.inMonth).first {
            let month = Patterns.months[scan.group(match, 1)!]!, year = scan.group(match, 2)
            if month == calendar.component(.month, from: today), year.map({ Int($0) == calendar.component(.year, from: today) }) ?? true { return .said(calendar.date(byAdding: .day, value: -1, to: resolve(1, month % 12 + 1, nil)!)!) }
            if let date = resolve(1, month, year) { return .said(date) }
        }
        return .none
    }

    /// The hour as said: with its part of the day, or the afternoon for a bare 1…7 («a las 5»). `spoken` false keeps it.
    static func hour(_ hour: Int, part: String?, spoken: Bool) -> Int {
        switch part {
        case "tarde": return hour < 12 ? hour + 12 : hour
        case "noche": return hour == 12 ? 0 : (6...11).contains(hour) ? hour + 12 : hour
        case "madrugada", "a": return hour == 12 ? 0 : hour
        case "p": return hour < 12 ? hour + 12 : hour
        case "manana": return hour
        default: return spoken && (1...7).contains(hour) ? hour + 12 : hour
        }
    }

    /// The ranges that say the time, its minutes after midnight and whether it was said as midnight.
    static func time(_ scan: CaptureScan) -> ([NSRange], Int, Bool)? {
        let loose = scan.matches(Patterns.dayPart).first
        func reading(_ match: NSTextCheckingResult, _ hour: Int, _ minute: Int, part: String?, spoken: Bool) -> ([NSRange], Int, Bool)? {
            guard hour < 24, minute < 60 else { return nil }
            // «mañana por la tarde a las 5»: the part of the day said apart.
            var ranges = [match.range], part = part
            if part == nil, let loose, hour <= 12 { part = scan.group(loose, 1); ranges.append(loose.range) }
            let h = Self.hour(hour, part: part, spoken: spoken)
            return (ranges, h * 60 + minute, h == 0 && minute == 0 && (part == "noche" || (part == "madrugada" && hour == 12)))
        }
        for match in scan.matches(Patterns.clock) {
            let digits = scan.group(match, 2)!, said = scan.group(match, 1) != nil, part = scan.group(match, 4) ?? scan.group(match, 5)
            // «Juan 3:16», «vídeo 9:16», «a escala 1:50»: a verse, a format or a ratio.
            if !said, part == nil, digits.count == 1, Int(digits)! < 6 || scan.folded.substring(with: match.range) == "9:16" { continue }
            if let value = reading(match, Int(digits)!, Int(scan.group(match, 3)!)!, part: part, spoken: said && digits.count == 1) { return value }
        }
        for match in scan.matches(Patterns.hour) {
            let digits = scan.group(match, 2)!, number = Patterns.number(digits), singular = scan.group(match, 1)!.hasSuffix("la")
            guard singular == (number == 1), !scan.startsNoun(after: match.range) else { continue }
            // «a las 17 horas» is an hour; «a las 3 horas» is a wait.
            if scan.group(match, 4) == "horas", number < 13 { continue }
            let part = scan.group(match, 7) ?? scan.group(match, 8)
            guard let (ranges, base, isMidnight) = reading(match, number, scan.group(match, 3).flatMap { Int($0) } ?? 0, part: part,
                                                          spoken: !digits.hasPrefix("0")) else { continue }
            var value = base, midnight = isMidnight
            if let sign = scan.group(match, 5), let word = scan.group(match, 6) {
                let extra = ["media": 30, "cuarto": 15][word] ?? Patterns.number(word)
                value = (value + (sign == "menos" ? -extra : extra) + 1440) % 1440
                midnight = false
            }
            return (ranges, value, midnight)
        }
        if let match = scan.matches(Patterns.midnight).first { return ([match.range], 0, true) }
        if let match = scan.matches(Patterns.noon).first { return ([match.range], 12 * 60, false) }
        return nil
    }

    /// «10:00-11:30», «de las 4 a las 6 de la tarde»: when it starts and how long it lasts.
    static func range(_ scan: CaptureScan) -> (NSRange, Int, Int)? {
        for match in scan.matches(Patterns.clockRange) {
            let v = (1...4).map { Int(scan.group(match, $0)!)! }
            guard v[0] < 24, v[1] < 60, v[2] < 24 || (v[2] == 24 && v[3] == 0), v[3] < 60 else { continue }
            let start = v[0] * 60 + v[1], end = v[2] * 60 + v[3], span = end > start ? end - start : 1440 - start + end
            if (5...720).contains(span) { return (match.range, start, span) }
        }
        for match in scan.matches(Patterns.hourRange) {
            let from = Int(scan.group(match, 1)!)!, to = Int(scan.group(match, 3)!)!, part = scan.group(match, 5)
            let m1 = scan.group(match, 2).flatMap { Int($0) } ?? 0, m2 = scan.group(match, 4).flatMap { Int($0) } ?? 0
            guard from < 24, to < 24, m1 < 60, m2 < 60, !scan.startsNoun(after: match.range) else { continue }
            for h1 in [hour(from, part: part, spoken: true), from] {
                for h2 in part == nil ? [hour(to, part: nil, spoken: true), to, to + 12] : [hour(to, part: part, spoken: true)] where h2 < 24 {
                    let start = h1 * 60 + m1, end = h2 * 60 + m2, span = end > start ? end - start : 1440 - start + end
                    // Over midnight only when the evening says so («de las 22 a las 2»).
                    if (5...720).contains(span), end > start || h1 >= 18 { return (match.range, start, span) }
                }
            }
        }
        return nil
    }

    /// How long a block lasts, once there is an hour: also «reunión de 30 min».
    static func duration(_ scan: CaptureScan) -> (NSRange, Int)? {
        func number(_ text: String) -> Double { text == "una" ? 1 : Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        let kinds: [(NSRegularExpression, (NSTextCheckingResult) -> Int)] = [
            (Patterns.hoursMinutes, { Int(number(scan.group($0, 1)!)) * 60 + Int(number(scan.group($0, 2)!)) }),
            (Patterns.hoursAndHalf, { Int(number(scan.group($0, 1)!)) * 60 + 30 }),
            (Patterns.hours, { Int((number(scan.group($0, 1)!) * 60).rounded()) }),
            (Patterns.minutes, { Int(scan.group($0, 1)!)! }),
            (Patterns.halfHour, { _ in 30 }),
        ]
        for (regex, value) in kinds {
            for match in scan.matches(regex) {
                let minutes = value(match), before = scan.word(before: match.range)
                guard (1...720).contains(minutes) else { continue }
                // «llamar en 10 min», «hace 2 horas», «las 24 horas de Le Mans»: when, not how long.
                if ["en", "hace", "cada", "los", "las", "unos", "unas", "a", "al", "tras", "dentro", "menos", "primeros", "ultimos"].contains(before) { continue }
                if before == "de" {
                    guard let of = scan.previousWord(before: match.range) else { continue }
                    return (NSUnionRange(of, match.range), minutes)
                }
                return (match.range, minutes)
            }
        }
        return nil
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
    static let repetition = NSRegularExpression(start + "(?:cada dia|todos los dias|a diario|diariamente|cada (?:\\d{1,3}|dos|tres|cuatro|cinco|seis|siete) dias"
        + "|cada (?:\\d{1,3}|dos|tres|cuatro|cinco|seis) (?:semanas|meses|anos)|cada (?:semana|mes|ano)|todas las semanas|todos los (?:meses|anos)|entre semana|de lunes a viernes|(?:los )?dias laborables|cada fin de semana|(?:los |cada |todos los )?fines de semana)" + end)
    static let everyDay = NSRegularExpression(start + "(?:cada dia|todos los dias|a diario|diariamente)" + end)
    /// «cada día 5» at the end, or «del mes»: «leer cada día 10 páginas» is every day.
    static let everyMonthDay = NSRegularExpression(start + "(?:cada dia (\\d{1,2})(?: del mes|(?=(?:\\s*#\\S+)*\\s*$))|(?:el |los )?(?:dias? )?(\\d{1,2}) de cada mes)" + end + "(?![:/.]\\d)(?!\\s*(?:h|horas?|mins?|minutos?)" + end + ")")
    static let everySome = NSRegularExpression(start + "(?:cada (?:(\\d{1,3}|dos|tres|cuatro|cinco|seis|siete) )?(dias?|semanas?|mes(?:es)?|anos?)|tod[oa]s l[oa]s (semanas|meses|anos))" + end)
    static let workdays = NSRegularExpression(start + "(?:entre semana|de lunes a viernes|(?:los )?dias laborables)" + end)
    static let weekends = NSRegularExpression(start + "(?:los|cada|todos los) fin(?:es)? de semana" + end)
    static let weekdayList = NSRegularExpression(start + "(todos los |los |cada )?((?:\(days))(?:\\s*(?:,|y)\\s*(?:el |los )?(?:\(days)))*)" + end)
    static let weekday = NSRegularExpression(days)

    static let dayAfterTomorrow = NSRegularExpression(start + "(?:para |desde )?pasado manana" + end)
    static let tomorrow = NSRegularExpression("(?<!\\bla |\\besta |\\bde )" + start + "(?:para |desde )?manana(?: mismo)?" + end)
    static let today = NSRegularExpression(start + "(?:para |desde )?hoy(?: mismo)?" + end)
    static let inDays = NSRegularExpression(start + "dentro de (\\d{1,2}|una?|dos|tres|cuatro|cinco|seis|siete|diez|quince) (dias?|semanas?)" + end)
    static let dayName = "lunes|martes|miercoles|jueves|viernes|sabado|domingo"
    /// Feasts and days gone: «Viernes Santo», «Domingo de Ramos», «el lunes pasado».
    static let notFeast = "(?!\\s+(?:santo|de ramos|de resurreccion|de pascua|negro|pasad[oa]))"
    static let singleWeekday = NSRegularExpression(start + "(?:para |desde )?(el proximo |este |el |proximo )?(\(dayName))(?: que viene)?" + end + notFeast)
    static let weekdayNextWeek = NSRegularExpression(start + "(?:para |desde )?(?:el )?(\(dayName)) de la (?:semana que viene|proxima semana|semana proxima)" + end)
    static let weekdayDate = NSRegularExpression(start + "(?:para |desde )?(?:el proximo |este |el )?(\(dayName)),? (?:dia )?(\\d{1,2})"
        + "(?:(?: de (\(monthPattern))|/(\\d{1,2}))(?:(?: de |/)(\\d{4}|\\d{2}))?)?" + end + "(?![:/.]\\d)(?!\\s*(?:h|horas?|mins?|minutos?)" + end + ")")
    static let numericDate = NSRegularExpression(start + "(?:para |desde )?(?:el )?(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?" + end + "(?!/)")
    static let namedDate = NSRegularExpression(start + "(?:para |desde )?(?:el )?(?:dia )?(\\d{1,2}) de (\(monthPattern))(?: (?:de|del) (\\d{4}))?" + end)
    static let runsOut = NSRegularExpression(start + "(?:caducan?|vencen?|expiran?|se renuevan?)" + end)
    static let inMonth = NSRegularExpression(start + "en (\(monthPattern))(?: (?:de|del) (\\d{4}))?" + end)
    static let dayOfMonth = NSRegularExpression(start + "(?:para |desde )?el dia (\\d{1,2})" + end + "(?![:/.]\\d)(?! de )")
    /// «Cumpleaños de Luis …», «el cumple de Ana …», «Marta cumple 30 años …»; not «preparar el cumpleaños de Luis».
    /// And «aniversario de Ana y Luis …».
    static let birthday = NSRegularExpression("^(?:el )?(?:cumple(?:anos)?|aniversario) del? \\S|^\\S+(?: \\S+)? cumple(?: \\d{1,3})? anos" + end)

    static let said = "a las|a la|sobre las|sobre la|a eso de las|a eso de la"
    static let part = "(?:\\s+de la (manana|tarde|noche|madrugada)|\\s*([ap])\\.?m\\.?)?"
    static let dayPart = NSRegularExpression(start + "por la (manana|tarde|noche)" + end)
    static let clockRange = NSRegularExpression(start + "(?:de |desde )?(?:a )?(?:las )?(\\d{1,2}):(\\d{2})\\s*(?:-|–|a|hasta)\\s*(?:las )?(\\d{1,2}):(\\d{2})" + end)
    static let hourRange = NSRegularExpression(start + "(?:de|desde) las? (\\d{1,2})(?::(\\d{2}))? (?:a|hasta) las? (\\d{1,2})(?::(\\d{2}))?(?![\\d:/])(?: de la (manana|tarde|noche))?" + end)
    static let clock = NSRegularExpression(start + "(?:(\(said)) )?(\\d{1,2}):(\\d{2})(?!\\d)(?:\\s*h" + end + ")?" + part + end)
    static let numbers = ["una": 1, "un": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7, "ocho": 8, "nueve": 9, "diez": 10,
                          "once": 11, "doce": 12, "quince": 15, "veinte": 20, "veinticinco": 25]
    static let hour = NSRegularExpression(start + "(\(said)) (\\d{1,2}|una|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce)(?![\\d:/])(?:\\.(\\d{2})(?!\\d))?"
        + "(?:\\s*(h|horas)" + end + ")?(?:\\s+(y|menos)\\s+(media|cuarto|(?:cinco|diez|veinte|veinticinco|\\d{1,2})(?=\\s*$|\\s*,|\\s+de la )))?(?:\\s+en punto)?" + part + end)
    static let midnight = NSRegularExpression(start + "(?:a )?(?:la )?medianoche" + end)
    static let noon = NSRegularExpression(start + "(?:a |al )?mediodia" + end)

    static let hoursMinutes = NSRegularExpression(start + "(?:durante )?(\\d{1,2}|una)\\s*(?:h|horas?)\\s*(?:y\\s*)?(\\d{1,2})(?:\\s*(?:min|mins|minutos?))?" + end)
    static let hoursAndHalf = NSRegularExpression(start + "(?:durante )?(\\d{1,2}|una)\\s*(?:h|horas?)\\s*y\\s*media" + end)
    static let hours = NSRegularExpression(start + "(?:durante )?(\\d{1,2}(?:[.,]\\d{1,2})?|una)\\s*(?:h|horas?)" + end)
    static let minutes = NSRegularExpression(start + "(?:durante )?(\\d{1,4})\\s*(?:min|mins|minutos?)" + end)
    static let halfHour = NSRegularExpression(start + "(?:durante )?media hora" + end)

    static func number(_ text: String) -> Int {
        numbers[text] ?? Int(text) ?? 0
    }

    static func isoWeekday(_ name: String) -> Int {
        ["lunes": 1, "martes": 2, "miercoles": 3, "jueves": 4, "viernes": 5, "sabado": 6, "domingo": 7][name.hasSuffix("os") ? String(name.dropLast()) : name]!
    }
}

import Foundation

/// Cached, lock-protected date formatters for Google Calendar API v3 (`yyyy-MM-dd`, RRULE UNTIL UTC).
enum GoogleDateFormat {
    private static let lock = NSLock()
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private static let utcUntilFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return f
    }()
    private static let utcDateUntilFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd"
        return f
    }()

    static func dayString(_ date: Date, timeZone: TimeZone = .current) -> String {
        lock.withLock {
            dayFormatter.timeZone = timeZone
            return dayFormatter.string(from: date)
        }
    }
    static func parseDay(_ text: String, timeZone: TimeZone = .current) -> Date? {
        lock.withLock {
            dayFormatter.timeZone = timeZone
            return dayFormatter.date(from: text)
        }
    }
    static func untilString(_ date: Date) -> String {
        lock.withLock { utcUntilFormatter.string(from: date) }
    }
    static func parseUntil(_ text: String) -> Date? {
        lock.withLock {
            if text.count > 8 { return utcUntilFormatter.date(from: text) }
            guard let d = utcDateUntilFormatter.date(from: text) else { return nil }
            return d.addingTimeInterval(86399)
        }
    }
}

/// Raw Google Calendar resource stored by `syncToken` incremental sync (`singleEvents=false`).
/// Captures standalone events, recurring masters (with `recurrence` + `timeZone`), and exception overrides
/// (including `status == "cancelled"` overrides so deleted instances stay suppressed locally).
struct GoogleRawRecord: Codable, Equatable {
    var event: CalendarEvent
    var etag: String?
    /// Original start timeZone of a recurring master (used for DST-safe local wall-clock expansion).
    var timeZone: String?
    /// True when this record is a recurring master (`recurrence` non-empty).
    var isMaster: Bool { !event.recurrence.isEmpty && !event.cancelled }
    /// True when this record is an exception override of a recurring series.
    var isOverride: Bool { !event.originalStart.isEmpty && event.seriesID != event.eventID }
    /// True when this record is a cancelled standalone event or master.
    var isDeletedRoot: Bool { event.cancelled && !isOverride }
}

/// Fast local RFC 5545 RRULE expander with strict exotic-rule detection.
/// Covers DAILY, WEEKLY (with BYDAY), MONTHLY (by monthday or nth BYDAY), YEARLY, INTERVAL, COUNT, UNTIL, WKST.
/// Anything outside this exact subset returns `canExpandLocally == false` so the backend uses Google's
/// `events.instances(calendarId, eventId, timeMin, timeMax)` selectively for that single master.
enum GoogleCalendarRecurrence {
    private static let supportedKeys: Set<String> = ["FREQ", "INTERVAL", "COUNT", "UNTIL", "BYDAY", "BYMONTHDAY", "WKST"]
    private static let weekdayMap: [String: Int] = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]

    struct Rule {
        enum Freq: String { case daily = "DAILY", weekly = "WEEKLY", monthly = "MONTHLY", yearly = "YEARLY" }
        struct ByDay { var ordinal: Int?; var weekday: Int } // Foundation weekday 1=Sun..7=Sat
        var freq: Freq
        var interval: Int
        var count: Int?
        var until: Date?
        var byDay: [ByDay]
        var byMonthDay: Int?
        var weekStart: Int // Foundation weekday (default MO=2)
    }

    private static let parsedLock = NSLock()
    /// Every rule line already read (nil: Google expands it). A calendar repeats the same few lines on each read, and reading
    /// an UNTIL costs a date formatter each time: it was most of what a gesture waited for.
    nonisolated(unsafe) private static var parsed: [String: Rule?] = [:]

    static func parse(_ rules: [String]) -> Rule? {
        guard rules.count == 1, let line = rules.first, line.hasPrefix("RRULE:") else { return nil }
        if let known = parsedLock.withLock({ parsed[line] }) { return known }
        let rule = read(line)
        parsedLock.withLock {
            if parsed.count >= 1024 { parsed = [:] }
            parsed.updateValue(rule, forKey: line)
        }
        return rule
    }

    private static func read(_ line: String) -> Rule? {
        var kv: [String: String] = [:]
        for part in line.dropFirst(6).split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            guard pair.count == 2 else { return nil }
            kv[pair[0]] = pair[1]
        }
        guard Set(kv.keys).isSubset(of: supportedKeys),
              let freq = kv["FREQ"].flatMap(Rule.Freq.init(rawValue:)) else { return nil }
        let interval = kv["INTERVAL"].flatMap(Int.init) ?? 1
        guard interval >= 1 else { return nil }
        let count = kv["COUNT"].flatMap(Int.init)
        if kv["COUNT"] != nil && (count == nil || count! < 1) { return nil }
        let until = kv["UNTIL"].flatMap(GoogleDateFormat.parseUntil)
        if kv["UNTIL"] != nil && until == nil { return nil }
        var byDay: [Rule.ByDay] = []
        if let rawDays = kv["BYDAY"] {
            for token in rawDays.split(separator: ",").map(String.init) {
                guard token.count >= 2 else { return nil }
                let code = String(token.suffix(2))
                guard let wd = weekdayMap[code] else { return nil }
                let prefix = String(token.dropLast(2))
                if prefix.isEmpty {
                    byDay.append(.init(ordinal: nil, weekday: wd))
                } else if let ord = Int(prefix), (-5...5).contains(ord), ord != 0 {
                    // Only single ordinal monthly rules are expanded locally; multi-ordinal falls back to Google.
                    guard freq == .monthly else { return nil }
                    byDay.append(.init(ordinal: ord, weekday: wd))
                } else { return nil }
            }
            if freq == .monthly && byDay.count > 1 { return nil }
        }
        var byMonthDay: Int?
        if let rawMD = kv["BYMONTHDAY"] {
            guard !rawMD.contains(","), let md = Int(rawMD), (1...31).contains(md) else { return nil }
            byMonthDay = md
        }
        let weekStart = kv["WKST"].flatMap { weekdayMap[$0] } ?? 2
        return Rule(freq: freq, interval: interval, count: count, until: until, byDay: byDay, byMonthDay: byMonthDay, weekStart: weekStart)
    }

    static func canExpandLocally(_ rules: [String]) -> Bool {
        parse(rules) != nil
    }

    /// Expands a recurring master into occurrence start dates intersecting `[rangeStart, rangeEnd)`.
    /// Preserves local wall-clock hour/minute across DST boundaries using `timeZone`.
    static func expandDates(rules: [String], masterStart: Date, duration: TimeInterval,
                            timeZone: TimeZone, rangeStart: Date, rangeEnd: Date,
                            hardCap: Int = 5000) -> [Date]? {
        guard let rule = parse(rules) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        cal.firstWeekday = rule.weekStart

        let startComps = cal.dateComponents([.hour, .minute, .second], from: masterStart)
        var results: [Date] = []
        var emitted = 0

        func accept(_ occStart: Date) -> Bool {
            if occStart < masterStart { return true }
            if let until = rule.until, occStart > until { return false }
            if let count = rule.count, emitted >= count { return false }
            emitted += 1
            let occEnd = occStart.addingTimeInterval(max(0, duration))
            if occStart < rangeEnd && (occEnd > rangeStart || (duration == 0 && occStart >= rangeStart)) {
                results.append(occStart)
            }
            if occStart >= rangeEnd { return false }
            return true
        }

        switch rule.freq {
        case .daily:
            var day = cal.startOfDay(for: masterStart)
            // Fast-forward when unbounded by COUNT and masterStart is far before rangeStart
            if rule.count == nil && day < rangeStart {
                let diffDays = max(0, (cal.dateComponents([.day], from: day, to: cal.startOfDay(for: rangeStart)).day ?? 0) - 1)
                let steps = diffDays / rule.interval
                if steps > 0, let jumped = cal.date(byAdding: .day, value: steps * rule.interval, to: day) { day = jumped }
            }
            var guardSteps = 0
            while guardSteps < hardCap {
                guardSteps += 1
                var comps = cal.dateComponents([.year, .month, .day], from: day)
                comps.hour = startComps.hour; comps.minute = startComps.minute; comps.second = startComps.second
                let occ = cal.date(from: comps) ?? day
                if !accept(occ) { break }
                guard let next = cal.date(byAdding: .day, value: rule.interval, to: day) else { break }
                day = next
            }

        case .weekly:
            let targetWeekdays: [Int] = rule.byDay.isEmpty
                ? [cal.component(.weekday, from: masterStart)]
                : Array(Set(rule.byDay.map(\.weekday)))
            // Order weekdays relative to WKST
            let ordered = targetWeekdays.sorted {
                (($0 - rule.weekStart + 7) % 7) < (($1 - rule.weekStart + 7) % 7)
            }
            let masterDay = cal.startOfDay(for: masterStart)
            let masterWd = cal.component(.weekday, from: masterDay)
            let offsetFromWkst = (masterWd - rule.weekStart + 7) % 7
            var weekBase = cal.date(byAdding: .day, value: -offsetFromWkst, to: masterDay) ?? masterDay
            if rule.count == nil && weekBase < rangeStart {
                let diffDays = max(0, (cal.dateComponents([.day], from: weekBase, to: cal.startOfDay(for: rangeStart)).day ?? 0) - 7)
                let weekSteps = diffDays / (7 * rule.interval)
                if weekSteps > 0, let jumped = cal.date(byAdding: .day, value: weekSteps * 7 * rule.interval, to: weekBase) {
                    weekBase = jumped
                }
            }
            var guardSteps = 0
            outer: while guardSteps < hardCap {
                guardSteps += 1
                for wd in ordered {
                    let delta = (wd - rule.weekStart + 7) % 7
                    guard let d = cal.date(byAdding: .day, value: delta, to: weekBase) else { continue }
                    var comps = cal.dateComponents([.year, .month, .day], from: d)
                    comps.hour = startComps.hour; comps.minute = startComps.minute; comps.second = startComps.second
                    let occ = cal.date(from: comps) ?? d
                    if !accept(occ) { break outer }
                }
                guard let nextWeek = cal.date(byAdding: .day, value: 7 * rule.interval, to: weekBase) else { break }
                weekBase = nextWeek
            }

        case .monthly:
            var monthStart = cal.date(from: cal.dateComponents([.year, .month], from: masterStart)) ?? masterStart
            let desiredDay = rule.byMonthDay ?? cal.component(.day, from: masterStart)
            var guardSteps = 0
            while guardSteps < hardCap {
                guardSteps += 1
                var candidate: Date?
                if let bd = rule.byDay.first {
                    let ord = bd.ordinal ?? ((cal.component(.day, from: masterStart) - 1) / 7 + 1)
                    var comps = cal.dateComponents([.year, .month], from: monthStart)
                    comps.weekday = bd.weekday; comps.weekdayOrdinal = ord
                    comps.hour = startComps.hour; comps.minute = startComps.minute; comps.second = startComps.second
                    candidate = cal.date(from: comps)
                    // Ensure date landed in the same month
                    if let c = candidate, cal.component(.month, from: c) != cal.component(.month, from: monthStart) { candidate = nil }
                } else {
                    if let range = cal.range(of: .day, in: .month, for: monthStart), desiredDay <= range.count {
                        var comps = cal.dateComponents([.year, .month], from: monthStart)
                        comps.day = desiredDay; comps.hour = startComps.hour; comps.minute = startComps.minute; comps.second = startComps.second
                        candidate = cal.date(from: comps)
                    }
                }
                if let occ = candidate, !accept(occ) { break }
                if monthStart >= rangeEnd { break }
                guard let nextMonth = cal.date(byAdding: .month, value: rule.interval, to: monthStart) else { break }
                monthStart = nextMonth
            }

        case .yearly:
            var yearStart = cal.date(from: cal.dateComponents([.year, .month, .day], from: masterStart)) ?? masterStart
            let mMonth = cal.component(.month, from: masterStart), mDay = cal.component(.day, from: masterStart)
            var guardSteps = 0
            while guardSteps < hardCap {
                guardSteps += 1
                var comps = cal.dateComponents([.year], from: yearStart)
                comps.month = mMonth; comps.day = mDay
                comps.hour = startComps.hour; comps.minute = startComps.minute; comps.second = startComps.second
                if let occ = cal.date(from: comps), cal.component(.month, from: occ) == mMonth, cal.component(.day, from: occ) == mDay {
                    if !accept(occ) { break }
                }
                if yearStart >= rangeEnd { break }
                guard let nextYear = cal.date(byAdding: .year, value: rule.interval, to: yearStart) else { break }
                yearStart = nextYear
            }
        }
        return results
    }

    /// What every read of a calendar needs from all its raw records, kept up to date as they change: walking 2.000 of them to
    /// find the few of a day cost more than drawing it.
    struct Index {
        struct Master { var start: Date, duration: TimeInterval, timeZone: TimeZone, allDay: Bool, rules: [String], expands: Bool }
        /// A standalone event or an exception with its own hours; in order of `start` once settled.
        struct Single { var id: String, start: Date, end: Date }
        private(set) var masters: [String: Master] = [:]
        private var singles: [Single] = [], settled = true
        /// Series id → the key of the occurrence replaced → the record that replaces it (also a cancelled one).
        private var overrides: [String: [String: String]] = [:]
        /// The longest single, so a read starts looking that much before its range.
        private var longest: TimeInterval = 0
        /// Series only Google can expand.
        var exotic: [String] { masters.filter { !$0.value.expands }.map(\.key) }
        func replaced(in series: String) -> [String: String] { overrides[series] ?? [:] }
        func overrideIDs(of series: String) -> [String] { overrides[series].map { Array($0.values) } ?? [] }

        mutating func insert(_ id: String, _ rec: GoogleRawIndexed) {
            let event = rec.event
            if !event.seriesID.isEmpty, event.seriesID != id {
                overrides[event.seriesID, default: [:]][event.originalStart.isEmpty ? id : overrideKey(event.originalStart, allDay: event.allDay)] = id
            }
            guard !event.cancelled, let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end) else { return }
            if !event.recurrence.isEmpty, event.originalStart.isEmpty || event.seriesID == id {
                masters[id] = Master(start: start, duration: max(0, end.timeIntervalSince(start)), timeZone: rec.timeZone.flatMap(TimeZone.init(identifier:)) ?? .current,
                                     allDay: event.allDay, rules: event.recurrence, expands: canExpandLocally(event.recurrence))
            } else {
                singles.append(Single(id: id, start: start, end: end)); settled = false
                longest = max(longest, end.timeIntervalSince(start))
            }
        }
        mutating func remove(_ id: String) {
            if masters.removeValue(forKey: id) == nil, let index = singles.firstIndex(where: { $0.id == id }) { singles.remove(at: index) }
            for (series, replaced) in overrides {
                guard let key = replaced.first(where: { $0.value == id })?.key else { continue }
                overrides[series]?[key] = nil; if overrides[series]?.isEmpty == true { overrides[series] = nil }
                break
            }
        }
        /// After one or many `insert`.
        mutating func settle() { if !settled { singles.sort { $0.start < $1.start }; settled = true } }
        /// The singles that touch `[start, end)`.
        func singles(from start: Date, to end: Date) -> [String] {
            var low = 0, high = singles.count
            let first = start.addingTimeInterval(-longest)
            while low < high { let middle = (low + high) / 2; if singles[middle].start < first { low = middle + 1 } else { high = middle } }
            return singles[low...].prefix { $0.start < end }.filter { $0.end > start || $0.start == $0.end && $0.start >= start }.map(\.id)
        }
    }

    /// Builds visible `CalendarEvent` instances in `[rangeStart, rangeEnd)` from a calendar's raw records
    /// (`syncToken` store) + selective server-expanded instances for any exotic RRULE masters.
    static func materialize(raw: GoogleRawMap,
                            exotic: [String: [CalendarEvent]],
                            rangeStart: Date, rangeEnd: Date) -> (events: [CalendarEvent], etags: [String: String]) {
        let index = raw.index
        var events: [CalendarEvent] = [], etags: [String: String] = [:]
        // An exception carries the rule of its series.
        func add(_ event: CalendarEvent, etag: String?) {
            var event = event
            if event.recurrence.isEmpty, !event.seriesID.isEmpty, event.seriesID != event.eventID, let master = index.masters[event.seriesID] { event.recurrence = master.rules }
            events.append(event)
            if let etag { etags[event.eventID] = etag }
        }
        for (id, master) in index.masters {
            guard let dates = knownDates(master, from: rangeStart, to: rangeEnd) else {
                // An exception Google lists here too is one of the singles, in its newest version.
                let replaced = Set(index.overrideIDs(of: id))
                for instance in exotic[id] ?? [] where !instance.cancelled && !replaced.contains(instance.eventID) {
                    guard let start = CalendarDates.parse(instance.start), let end = CalendarDates.parse(instance.end),
                          start < rangeEnd && end > rangeStart || start == end && start >= rangeStart && start < rangeEnd else { continue }
                    add(instance, etag: raw[instance.eventID]?.etag ?? raw[id]?.etag)
                }
                continue
            }
            guard !dates.isEmpty, let rec = raw[id] else { continue }
            let replaced = index.replaced(in: id)
            for start in dates {
                let text = CalendarDates.text(start)
                // The exception is one of the singles below, wherever it was moved to; a cancelled one leaves the hole.
                if !replaced.isEmpty, replaced[overrideKey(text, allDay: master.allDay)] != nil { continue }
                var instance = rec.event
                instance.eventID = syntheticInstanceID(seriesID: id, start: start, allDay: master.allDay, timeZone: master.timeZone)
                instance.seriesID = id
                instance.originalStart = text; instance.start = text
                instance.end = CalendarDates.text(start.addingTimeInterval(master.duration))
                instance.recurrent = true
                add(instance, etag: rec.etag)
            }
        }
        for id in index.singles(from: rangeStart, to: rangeEnd) {
            if let rec = raw[id] { add(rec.event, etag: rec.etag) }
        }
        return (events, etags)
    }

    /// Every gesture reads the same few days again and a rule gives the same dates for them each time.
    private static func knownDates(_ master: Index.Master, from start: Date, to end: Date) -> [Date]? {
        let question = Expansion(rules: master.rules, start: master.start, duration: master.duration, zone: master.timeZone, from: start, to: end)
        expansionLock.lock(); defer { expansionLock.unlock() }
        if let known = expansions[question] { return known }
        let dates = expandDates(rules: master.rules, masterStart: master.start, duration: master.duration, timeZone: master.timeZone, rangeStart: start, rangeEnd: end)
        if expansions.count >= 2048 { expansions = [:] }
        expansions[question] = .some(dates)
        return dates
    }
    private struct Expansion: Hashable { var rules: [String], start: Date, duration: TimeInterval, zone: TimeZone, from: Date, to: Date }
    private static let expansionLock = NSLock()
    nonisolated(unsafe) private static var expansions: [Expansion: [Date]?] = [:]

    static func overrideKey(_ isoText: String, allDay: Bool) -> String {
        guard let date = CalendarDates.parse(isoText) else { return isoText }
        if allDay { return GoogleDateFormat.dayString(date) }
        return String(Int(date.timeIntervalSince1970.rounded()))
    }

    /// Google Calendar deterministic instance ID format: `<masterId>_<yyyyMMddTHHmmssZ>` (or `<masterId>_<yyyyMMdd>` for all-day).
    /// Google accepts PATCH/DELETE directly on this exact instance ID!
    static func syntheticInstanceID(seriesID: String, start: Date, allDay: Bool, timeZone: TimeZone) -> String {
        if allDay {
            let day = GoogleDateFormat.dayString(start, timeZone: timeZone).replacingOccurrences(of: "-", with: "")
            return "\(seriesID)_\(day)"
        }
        return "\(seriesID)_\(GoogleDateFormat.untilString(start))"
    }
}

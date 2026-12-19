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

    static func parse(_ rules: [String]) -> Rule? {
        guard rules.count == 1, let line = rules.first, line.hasPrefix("RRULE:") else { return nil }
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

    /// Builds visible `CalendarEvent` instances in `[rangeStart, rangeEnd)` from a calendar's raw records
    /// (`syncToken` store) + selective server-expanded instances for any exotic RRULE masters.
    static func materialize(raw: [String: GoogleRawRecord],
                            exotic: [String: [CalendarEvent]],
                            rangeStart: Date, rangeEnd: Date) -> (events: [CalendarEvent], etags: [String: String]) {
        var overridesBySeries: [String: [String: GoogleRawRecord]] = [:]
        var movedOverridesSeen: Set<String> = []
        for (_, rec) in raw where rec.isOverride {
            let key = overrideKey(rec.event.originalStart, allDay: rec.event.allDay)
            overridesBySeries[rec.event.seriesID, default: [:]][key] = rec
        }

        var events: [CalendarEvent] = []
        var etags: [String: String] = [:]

        func overlaps(_ ev: CalendarEvent) -> Bool {
            guard let s = CalendarDates.parse(ev.start), let e = CalendarDates.parse(ev.end) else { return false }
            return s < rangeEnd && e > rangeStart || (s == e && s >= rangeStart && s < rangeEnd)
        }

        for (id, rec) in raw {
            if rec.isOverride || rec.isDeletedRoot || rec.event.cancelled { continue }
            if rec.isMaster {
                guard let masterStart = CalendarDates.parse(rec.event.start),
                      let masterEnd = CalendarDates.parse(rec.event.end) else { continue }
                let duration = max(0, masterEnd.timeIntervalSince(masterStart))
                let tz = rec.timeZone.flatMap(TimeZone.init(identifier:)) ?? .current
                if let dates = expandDates(rules: rec.event.recurrence, masterStart: masterStart, duration: duration,
                                           timeZone: tz, rangeStart: rangeStart, rangeEnd: rangeEnd) {
                    let seriesOverrides = overridesBySeries[id] ?? [:]
                    for occStart in dates {
                        let startText = CalendarDates.text(occStart)
                        let oKey = overrideKey(startText, allDay: rec.event.allDay)
                        if let ov = seriesOverrides[oKey] {
                            movedOverridesSeen.insert(ov.event.eventID)
                            if !ov.event.cancelled, overlaps(ov.event) {
                                var ev = ov.event
                                if ev.recurrence.isEmpty { ev.recurrence = rec.event.recurrence }
                                events.append(ev)
                                if let tag = ov.etag { etags[ev.eventID] = tag }
                            }
                            continue
                        }
                        var inst = rec.event
                        inst.eventID = syntheticInstanceID(seriesID: id, start: occStart, allDay: rec.event.allDay, timeZone: tz)
                        inst.seriesID = id
                        inst.originalStart = startText
                        inst.start = startText
                        inst.end = CalendarDates.text(occStart.addingTimeInterval(duration))
                        inst.recurrent = true
                        events.append(inst)
                        if let tag = rec.etag { etags[inst.eventID] = tag }
                    }
                } else if let serverInstances = exotic[id] {
                    for var inst in serverInstances where !inst.cancelled && overlaps(inst) {
                        if inst.recurrence.isEmpty { inst.recurrence = rec.event.recurrence }
                        events.append(inst)
                        if let tag = raw[inst.eventID]?.etag ?? rec.etag { etags[inst.eventID] = tag }
                    }
                }
            } else {
                if overlaps(rec.event) {
                    events.append(rec.event)
                    if let tag = rec.etag { etags[rec.event.eventID] = tag }
                }
            }
        }

        // Also include moved overrides whose originalStart was outside [rangeStart, rangeEnd)
        // but whose new start/end moved INTO [rangeStart, rangeEnd)!
        for (_, rec) in raw where rec.isOverride && !rec.event.cancelled && !movedOverridesSeen.contains(rec.event.eventID) {
            if overlaps(rec.event) {
                var ev = rec.event
                if ev.recurrence.isEmpty, let masterRules = raw[ev.seriesID]?.event.recurrence {
                    ev.recurrence = masterRules
                }
                events.append(ev)
                if let tag = rec.etag { etags[ev.eventID] = tag }
            }
        }

        return (events, etags)
    }

    private static func overrideKey(_ isoText: String, allDay: Bool) -> String {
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

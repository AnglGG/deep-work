import Foundation

/// One of the things today's notice speaks of: a task that is due, a delivery, a birthday or a date still to come.
public struct DayThing: Equatable, Sendable {
    public var id: String, title: String, minutes: Int?
    /// Alone, what the notice says.
    var alone: String, detail: String
    /// The same date told by two calendars.
    var key: String?
    /// One of his plans, that gives its name to the day; or what one still to come lacks.
    var plan = false, ahead = false
}

extension NoticePlan {
    /// The dates: one notice at nine with all there is that day, and before it, in time, what `AheadPlan` says; deliveries, three days ahead. Also the ones gone by that day or
    /// before, for `again`. `said`: on what morning each was said ahead.
    static func dates(_ agenda: Agenda, said: [String: Day] = [:], now: Date, _ calendar: Calendar) -> [PlannedNotice] {
        let today = Day(now, calendar), ahead = agenda.ahead(from: today, calendar); var all: [PlannedNotice] = [], days: [Day: [DayThing]] = [:]
        for r in agenda.reminders.sorted(by: { !$0.id.hasPrefix("event:") && $1.id.hasPrefix("event:") }) + agenda.strangers(from: today, calendar) {
            let kind = r.yearly || r.id.hasPrefix("event:") ? Ahead.read(r.title, date: true) : nil, person: String? = if case let .birthday(who) = kind { who } else { nil }
            if r.isPlan { if r.day >= today { days[r.day, default: []].append(DayThing(id: r.id, title: r.title, minutes: nil, alone: "Hoy, " + r.title, detail: agenda.says(r, on: r.day, now: now, calendar), plan: true)) }; continue }
            for day in r.yearly ? [r.next(from: today, calendar), r.next(from: r.next(from: today, calendar).adding(1, calendar), calendar)] : [r.day] {
                // Of one that everybody knows, what is said before is said below, or he does not want it.
                if kind == nil, !ahead.contains(where: { $0.known != nil && $0.day == day && $0.isNamed(in: r.title) }) { all.append(PlannedNotice(id: "\(r.id)-\(day)-antes", title: "\(r.title), en 3 días", body: "", at: day.adding(-3, calendar).at(minutes: 10 * 60, calendar), alone: agenda.settles(r.id))) }
                // Google and Reminders may both say the same birthday.
                let key = kind.map { Ahead(kind: $0, title: r.title, day: day, contact: r.contact).key }
                if person != nil, days[day]?.contains(where: { $0.key == key }) == true { continue }
                days[day, default: []].append(DayThing(id: r.id, title: r.title, minutes: r.minutes, alone: person.map { "Hoy cumple \($0)" } ?? r.title, detail: r.minutes.map { "Hoy a las " + Spanish.clock(minutes: $0) } ?? "", key: key))
            }
        }
        // The ones that everybody knows, if he said yes.
        for one in ahead where one.known.map({ agenda.answers?[$0] == .yes }) == true && days[one.day]?.contains(where: { $0.key == nil && one.isNamed(in: $0.title) }) != true {
            let name = one.kind == .kings ? "Reyes" : one.title; days[one.day, default: []].append(DayThing(id: one.key, title: name, minutes: nil, alone: "Hoy es \(one.kind == .father || one.kind == .mother ? "el " : "")\(name)", detail: ""))
        }
        for task in agenda.pending(at: now) { if let due = task.due, agenda.plan(of: task.id)?.day != due, days[due]?.contains(where: { $0.id == task.id }) != true {
            days[due, default: []].append(DayThing(id: task.id, title: task.title, minutes: nil, alone: task.title, detail: "Es para hoy"))
        } }
        // What his plans lack, on mornings before them: by itself, with its buttons, or in a line of what that morning says already.
        let (mornings, tonight) = NudgePlan.places(agenda, now: now, calendar), many = Dictionary(grouping: mornings, by: \.morning)
        for place in tonight { all.append(NudgePlan.notice(place, at: today.at(minutes: NudgePlan.evening, calendar))) }
        for (day, places) in many {
            if places.count == 1, days[day] == nil { all.append(NudgePlan.notice(places[0], at: nine(day, calendar))) }
            else { days[day, default: []] += places.map { DayThing(id: $0.key, title: $0.line, minutes: nil, alone: $0.title, detail: $0.body, ahead: true) } }
        }
        for place in NudgePlan.loose(agenda, now: now, calendar) where days[place.morning] == nil && many[place.morning] == nil { all.append(NudgePlan.notice(place, at: nine(place.morning, calendar))) }
        let spoken = Set(days.keys).union(all.filter { $0.nudge != nil }.map { Day($0.at, calendar) })
        func line(_ one: Ahead, _ key: String, _ day: Day) { days[day, default: []].append(DayThing(id: AheadPlan.prefix + key, title: one.says(on: day, calendar), minutes: nil, alone: one.says(on: day, calendar), detail: "", key: key)) }
        for place in AheadPlan.places(agenda, said: said, busy: spoken, now: now, calendar) {
            if place.alone { all.append(AheadPlan.notice(place.one, key: place.key, last: place.last, on: place.morning, agenda, calendar)) } else { line(place.one, place.key, place.morning) }
        }
        // Said this morning, with the rest of today: it stays there, also once the rest is done.
        for one in ahead { for key in [one.key, one.key + AheadPlan.again] + one.also.filter({ $0 != one.key }) where said[key] == today && nine(today, calendar) <= now { line(one, key, today) } }
        return all + days.compactMap { digest($1, in: agenda, on: $0, calendar) }
    }
    /// Just before nine: what begins at nine, a block or a meeting (that says so a minute before), comes after it, and is the one on top.
    static func nine(_ day: Day, _ calendar: Calendar) -> Date { day.at(minutes: 9 * 60, calendar).addingTimeInterval(-61) }
    /// The name is the day's, so there is never a second one.
    private static func digest(_ things: [DayThing], in agenda: Agenda, on day: Day, _ calendar: Calendar) -> PlannedNotice? {
        guard let first = things.first else { return nil }
        // The day is that plan's: its hours, what it lacks, and whatever else there is.
        if let plan = things.first(where: \.plan), things.count > 1 {
            let rest = things.filter { $0.id != plan.id }.map(\.title)
            return PlannedNotice(id: "hoy-\(day)", title: plan.alone, body: ([plan.detail].filter { !$0.isEmpty } + rest).joined(separator: "\n"), at: nine(day, calendar), things: things)
        }
        // What has an hour goes first; the rest, as it came.
        let list = things.enumerated().sorted { ($0.element.minutes ?? 1440, $0.offset) < ($1.element.minutes ?? 1440, $1.offset) }.map(\.element)
        let lines = list.map { thing in (thing.minutes.map { Spanish.clock(minutes: $0) + " · " } ?? "") + thing.title }
        return PlannedNotice(id: "hoy-\(day)", title: list.count == 1 ? first.alone : list.allSatisfy(\.ahead) ? "Que no se te olvide" : "Hoy: \(list.count) cosas", body: list.count == 1 ? first.detail : lines.joined(separator: "\n"),
                             at: nine(day, calendar), things: list, alone: list.count == 1 ? agenda.settles(first.id) : nil)
    }
    /// One already given, as it would be said now: today's, only of what it spoke of (`things`); a date still to come, with the days that are left, while nothing has been said to
    /// it. nil: nothing of it is so any more.
    public static func again(_ id: String, _ things: [String], _ agenda: Agenda, said: [String: Day] = [:], now: Date, _ calendar: Calendar) -> PlannedNotice? {
        let today = Day(now, calendar)
        if let one = agenda.ahead(from: today.adding(1, calendar), calendar).first(where: { ([$0.key, $0.key + AheadPlan.again] + $0.also).contains { AheadPlan.prefix + $0 == id } }) {
            let last = id.hasSuffix(AheadPlan.again), answer = agenda.answers?[one.key]
            if one.known.map({ agenda.answers?[$0] == .never }) == true || agenda.has(one, calendar) { return nil }
            switch answer { case .done, .never: return nil; case .later where !last: return nil; default: return AheadPlan.notice(one, key: String(id.dropFirst(AheadPlan.prefix.count)), last: last, on: today, agenda, calendar) }
        }
        guard let notice = dates(agenda, said: said, now: now, calendar).first(where: { $0.id == id && Day($0.at, calendar) == today }) else { return nil }
        return notice.things.isEmpty ? notice : digest(notice.things.filter { things.contains($0.id) }, in: agenda, on: today, calendar)
    }
}
extension PlannedNotice {
    /// The dates it says before they come: its own, or the lines of the day's.
    var saying: [String] { ahead != nil ? [String(id.dropFirst(AheadPlan.prefix.count))] : things.filter { $0.id.hasPrefix(AheadPlan.prefix) }.map { String($0.id.dropFirst(AheadPlan.prefix.count)) } }
}

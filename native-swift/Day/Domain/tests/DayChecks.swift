import Foundation
@testable import DayDomain

private let day = Date(timeIntervalSince1970: 1_798_588_800)
private func at(_ h: Double) -> Date { day.addingTimeInterval(h * 3600) }
private func slot(_ id: String, _ a: Double, _ b: Double, fixed: Bool = false) -> DaySlot { DaySlot(id: id, start: at(a), end: at(b), fixed: fixed) }
private func hours(_ x: DayArrangement?, _ id: String) -> [Double]? { x?.slots.first { $0.id == id }.map { [$0.start.timeIntervalSince(day) / 3600, $0.end.timeIntervalSince(day) / 3600] } }

func dayChecks(_ checks: Checks) throws {
    // Colour
    try checks.check("8:00 is the first stop", DayColor.at(hour: 8) == DayRGB(red: 124.0/255, green: 172.0/255, blue: 1))
    try checks.check("before 8:00 stays as 8:00", DayColor.at(hour: 3) == DayColor.at(hour: 8))
    try checks.check("past midnight stays as 24", DayColor.at(hour: 30) == DayColor.at(hour: 24))
    try checks.check("colour is continuous at every stop", DayColor.stops.dropFirst().dropLast().allSatisfy { s in
        let a = DayColor.at(hour: s.hour - 0.001), b = DayColor.at(hour: s.hour + 0.001); return abs(a.red - b.red) < 0.01 && abs(a.green - b.green) < 0.01 && abs(a.blue - b.blue) < 0.01 })
    try checks.check("text over any hour reads at 4.5:1", stride(from: 8.0, through: 24, by: 0.05).allSatisfy {
        let c = DayColor.at(hour: $0), l = c.luminance; return (c.wantsBlackText ? (l + 0.05) / 0.05 : 1.05 / (l + 0.05)) >= 4.5 })
    try checks.check("a planned title reads on black at 4.5:1", stride(from: 8.0, through: 24, by: 0.05).allSatisfy { (DayColor.title(hour: $0).luminance + 0.05) / 0.05 >= 4.5 })
    try checks.check("gradient keeps both ends", DayColor.gradient(from: 10, to: 13).first == DayColor.at(hour: 10) && DayColor.gradient(from: 10, to: 13).last == DayColor.at(hour: 13))

    // Push
    let today = [slot("bd", 8, 9.25), slot("daily", 9.5, 10, fixed: true), slot("pagos", 10, 13), slot("comer", 14, 15, fixed: true),
                 slot("danza", 15.5, 17), slot("gestor", 17.5, 18), slot("futbol", 19, 20.5, fixed: true), slot("arte", 21.25, 22.75)]
    func move(_ id: String, _ h: Double) -> DayArrangement? { DayPush.move(id, to: at(h), in: today, now: at(11.7), dayEnd: at(24)) }
    let pushed = move("danza", 16.75)
    try checks.check("the next block steps aside", hours(pushed, "danza") == [16.75, 18.25] && hours(pushed, "gestor") == [18.25, 18.75] && pushed?.pushed == ["gestor"])
    try checks.check("meetings never move", hours(pushed, "futbol") == [19, 20.5] && hours(pushed, "comer") == [14, 15])
    try checks.check("untouched blocks stay", hours(pushed, "arte") == [21.25, 22.75])
    try checks.check("dropped on a meeting it lands after it", hours(move("danza", 19.5), "danza") == [20.5, 22])
    try checks.check("a pushed block jumps the meeting", hours(move("danza", 17), "gestor") == [18.5, 19])
    try checks.check("never before now", hours(move("gestor", 8), "gestor") == [13, 13.5])
    /// Minutes after ten.
    func pushedOn(_ start: Double, _ now: Double) -> Double { DayPush.later(than: at(10).addingTimeInterval(start * 60), now: at(10).addingTimeInterval(now * 60)).timeIntervalSince(at(10)) / 60 }
    try checks.check("«En 15 min»: after its hour, or after now when it is pressed late", pushedOn(0, 0) == 15 && pushedOn(0, 1) == 15 && pushedOn(0, 20) == 35 && pushedOn(5, 5) == 20)
    let late = move("danza", 22)
    try checks.check("what no longer fits stays at its hour, and it is said", late?.overflow == ["arte"] && hours(late, "arte") == [21.25, 22.75] && late?.pushed == [])
    try checks.check("a block that fits nowhere does not move", move("danza", 23.5) == nil)
    try checks.check("fixed and unknown are refused", move("comer", 16) == nil && move("nadie", 16) == nil)
    try checks.check("order given is kept", pushed?.slots.map(\.id) == today.map(\.id))
    // One that goes on past midnight.
    let night = today + [slot("noche", 23.5, 25.5)]
    let far = DayPush.move("danza", to: at(16.75), in: night, now: at(11.7), dayEnd: at(24)), near = DayPush.move("arte", to: at(22.25), in: night, now: at(11.7), dayEnd: at(24))
    try checks.check("a block past midnight that nobody touches stays", far?.overflow == [] && hours(far, "noche") == [23.5, 25.5] && far?.pushed == ["gestor"])
    try checks.check("…and steps aside as the others do", near?.overflow == [] && hours(near, "noche") == [23.75, 25.75] && near?.pushed == ["noche"])
    let longer = DayPush.resize("pagos", to: at(13.5), in: today, now: at(11.7), dayEnd: at(24))
    try checks.check("the running block stretches", hours(longer, "pagos") == [10, 13.5])
    try checks.check("it stops at the next meeting", hours(DayPush.resize("pagos", to: at(16), in: today, now: at(11.7), dayEnd: at(24)), "pagos") == [10, 14])
    try checks.check("stretching pushes", hours(DayPush.resize("danza", to: at(17.75), in: today, now: at(11.7), dayEnd: at(24)), "gestor") == [17.75, 18.25])
    try checks.check("never shorter than the minimum", hours(DayPush.resize("danza", to: at(15), in: today, now: at(11.7), dayEnd: at(24)), "danza") == [15.5, 15.75])
    for id in ["danza", "gestor", "arte"] { for q in stride(from: 11.75, to: 23.5, by: 0.25) {
        guard let r = move(id, q) else { continue }
        let s = r.slots.filter { !r.overflow.contains($0.id) }.sorted { $0.start < $1.start }
        try checks.check("no overlap moving \(id) to \(q)", zip(s, s.dropFirst()).allSatisfy { $0.end <= $1.start } && r.slots.count == today.count)
    } }

    // Gaps
    let gaps = DayGaps.free(in: today, from: at(11.75), to: at(23))
    try checks.check("free time of the day", gaps.map { $0.start } == [13, 15, 17, 18, 20.5].map(at) && gaps.first?.end == at(14))
    try checks.check("one hour at most", DayGaps.place(in: DayGaps.free(in: [], from: at(9), to: at(23)), after: at(9)) == DateInterval(start: at(9), end: at(10)))
    try checks.check("a short gap gives what it has", DayGaps.place(in: gaps, after: at(14.2)) == DateInterval(start: at(15), end: at(15.5)))
    try checks.check("a full day has no place", DayGaps.place(in: [], after: at(9)) == nil)

    // A past block goes to the next free time
    var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
    let ahead = [slot("daily", 16.25, 16.9, fixed: true), slot("danza", 17.5, 19), slot("cena", 21, 23, fixed: true), slot("clase", 33, 34, fixed: true)]
    func later(_ a: Double, _ b: Double, now: Double = 16 + 20.0 / 60, _ busy: [DaySlot] = ahead, keeping: Double? = nil) -> Double? {
        DayGaps.later(slot("x", a, b), now: at(now), keeping: keeping.map(at), utc) { day in busy.filter { $0.start < day.end && $0.end > day.start } }.map { $0.timeIntervalSince(day) / 3600 }
    }
    try checks.check("whole, on a quarter, in the first free time from now", later(13, 13.5) == 17 && later(8, 9.25) == 19)
    try checks.check("free now: the next quarter; free since a quarter: that one", later(8, 9, now: 12.1, []) == 12.25 && later(8, 9, now: 12.25 + 40.0 / 3600, []) == 12.25)
    try checks.check("up to midnight exactly", later(8, 9, now: 22.5) == 23 && later(8, 9, now: 23.1) == 32)
    try checks.check("today full: tomorrow from its own hour, after what is there", later(9.5, 12.5) == 34 && later(6, 9, []) == 16.5 && later(6, 9, now: 22, []) == 30)
    try checks.check("neither day has it: nowhere", later(9.5, 12.5, ahead + [slot("viaje", 34, 47, fixed: true)]) == nil)
    try checks.check("a block of another day comes to today", later(-14, -13) == 19)
    try checks.check("before eight, the day has not begun", later(-2, -1, now: 1, []) == 8)
    try checks.check("the hour offered stays while it holds", later(13, 13.5, keeping: 19) == 19 && later(13, 13.5, keeping: 37) == 37 && later(13, 13.5, keeping: 17.25) == 17)
    try checks.check("gone by or taken, the next one", later(13, 13.5, now: 17.1, keeping: 17) == 19 && later(13, 13.5, ahead + [slot("nuevo", 17, 17.25)], keeping: 17) == 19)
    try checks.check("a day not known yet offers nothing", DayGaps.later(slot("x", 8, 9), now: at(12), utc) { _ in nil } == nil)
}

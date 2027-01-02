import Foundation

/// What is in something he said, once read by who understands it (`integrations/entender`): what takes days, what has an hour and what has to be done.
/// Neither app waits for it to keep his words: they are saved as he said them, and this takes their place when it comes.
public struct CaptureSense: Codable, Equatable, Sendable {
    public struct Plan: Codable, Equatable, Sendable {
        /// «yyyy-MM-dd», as all the days here. `until`: the last one, if there are several.
        public var name: String, day: String, until: String?
        public init(name: String, day: String, until: String? = nil) { self.name = name; self.day = day; self.until = until }
        enum CodingKeys: String, CodingKey { case name = "nombre", day = "dia", until = "hasta" }
    }
    public struct Event: Codable, Equatable, Sendable {
        public var title: String, day: String, time: String, minutes: Int, plan: String?
        public init(title: String, day: String, time: String, minutes: Int = 60, plan: String? = nil) { self.title = title; self.day = day; self.time = time; self.minutes = minutes; self.plan = plan }
        enum CodingKeys: String, CodingKey { case title = "titulo", day = "dia", time = "hora", minutes = "minutos", plan }
    }
    public struct Task: Codable, Equatable, Sendable {
        public var title: String, day: String?, plan: String?
        public init(title: String, day: String? = nil, plan: String? = nil) { self.title = title; self.day = day; self.plan = plan }
        enum CodingKeys: String, CodingKey { case title = "titulo", day = "dia", plan }
    }
    public var plans: [Plan], events: [Event], tasks: [Task]
    public init(plans: [Plan] = [], events: [Event] = [], tasks: [Task] = []) { self.plans = plans; self.events = events; self.tasks = tasks }
    enum CodingKeys: String, CodingKey { case plans = "planes", events = "citas", tasks = "tareas" }
    public var count: Int { plans.count + events.count + tasks.count }
}

extension CaptureSense {
    /// Whether what he wrote is worth reading again. «Llamar a Marta mañana a las 10» the field understands by itself, at once and with no network.
    /// `plans`: the names of those there are.
    public static func isWorth(_ text: String, plans: [String]) -> Bool {
        let words = bare(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard words.count > 2 else { return false }
        if words.count > 11 { return true }
        // «del 4 al 6», «del lunes al miércoles».
        if zip(words.indices, words).contains(where: { i, word in word == "del" && words.dropFirst(i + 1).prefix(4).contains("al") }) { return true }
        return plans.contains { name in let own = bare(name).split { !$0.isLetter && !$0.isNumber }.map(String.init); return !own.isEmpty && words.count >= own.count && (0...(words.count - own.count)).contains { Array(words[$0..<$0 + own.count]) == own } }
    }
    static func bare(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES")) }
    public static func same(_ one: String, _ other: String) -> Bool { bare(one).trimmingCharacters(in: .whitespaces) == bare(other).trimmingCharacters(in: .whitespaces) }

    /// What is asked: his words, what day it is, and what he has ahead.
    public static func question(_ text: String, now: Date, calendar: Calendar, plans: [Plan]) throws -> Data {
        struct Question: Encodable { var texto: String, hoy: String, planes: [Plan] }
        let words = DateFormatter(); words.locale = Locale(identifier: "es_ES"); words.calendar = calendar; words.timeZone = calendar.timeZone; words.dateFormat = "EEEE yyyy-MM-dd"
        return try JSONEncoder().encode(Question(texto: text, hoy: words.string(from: now), planes: plans))
    }
    /// What was answered, without what cannot be: a day that does not exist or has gone by, or something for a plan nobody has named. nil: nothing was understood.
    public static func answer(_ data: Data, now: Date, calendar: Calendar, plans: [Plan]) -> CaptureSense? {
        guard var sense = try? JSONDecoder().decode(CaptureSense.self, from: data) else { return nil }
        let today = key(now, calendar)
        func valid(_ day: String) -> Bool { date(day, calendar) != nil && day >= today }
        sense.plans = sense.plans.compactMap { plan in
            guard !plan.name.isEmpty, date(plan.day, calendar) != nil, max(plan.day, plan.until ?? "") >= today else { return nil }
            var plan = plan; if let until = plan.until, until <= plan.day || date(until, calendar) == nil { plan.until = nil }
            return plan
        }
        let names = sense.plans.map(\.name) + plans.map(\.name)
        func named(_ plan: String?) -> String? { plan.flatMap { one in names.first { same($0, one) } } }
        // With no day that can be, it is still something to do.
        let lost = sense.events.filter { !valid($0.day) }
        sense.events = sense.events.filter { valid($0.day) }.map { var event = $0; event.plan = named($0.plan); return event }
        sense.tasks = (sense.tasks + lost.map { Task(title: $0.title, plan: $0.plan) }).map { task in
            var task = task; if let day = task.day, !valid(day) { task.day = nil }
            task.plan = named(task.plan); return task
        }
        return sense.count == 0 ? nil : sense
    }
    private static func key(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    public static func date(_ key: String, _ calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])), Self.key(date, calendar) == key else { return nil }
        return date
    }
}

/// Where it is asked, and with what key. The Mac has it in a file of its own; the iPhone gets it from the Mac, over his own iCloud.
public struct CaptureReader: Codable, Hashable, Sendable {
    public var url: String, key: String
    public init(url: String, key: String) { self.url = url; self.key = key }
    enum CodingKeys: String, CodingKey { case url, key = "clave" }
    public static let patience: TimeInterval = 25
    public func request(_ body: Data) -> URLRequest? {
        guard let url = URL(string: url), url.scheme == "https" else { return nil }
        var request = URLRequest(url: url, timeoutInterval: Self.patience)
        request.httpMethod = "POST"; request.httpBody = body
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization"); request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }
}

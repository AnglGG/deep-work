import Foundation

/// One distracting app as Ángel names it, with every bundle ID it has on the Mac and the iPhone.
public struct DistractionApp: Codable, Hashable, Sendable {
    public var name: String
    public var bundleIDs: [String]
    public init(name: String, bundleIDs: [String]) { self.name = name; self.bundleIDs = bundleIDs }
}

/// The apps that count as distraction inside a deep block (editable in Ajustes; `standard` when never edited).
///
/// Only bundle IDs are known (titles and URLs are never recorded), so a website in a Mac browser is not seen:
/// YouTube or X count on the Mac only through their own app.
public struct DistractionList: Codable, Equatable, Sendable {
    public var apps: [DistractionApp]
    public init(apps: [DistractionApp]) { self.apps = apps }

    public static let standard = DistractionList(apps: [
        DistractionApp(name: "TikTok", bundleIDs: ["com.zhiliaoapp.musically", "com.ss.iphone.ugc.Ame"]),
        DistractionApp(name: "Instagram", bundleIDs: ["com.burbn.instagram"]),
        DistractionApp(name: "YouTube", bundleIDs: ["com.google.ios.youtube"]),
        DistractionApp(name: "X", bundleIDs: ["com.atebits.Tweetie2"]),
        DistractionApp(name: "Facebook", bundleIDs: ["com.facebook.Facebook"]),
        DistractionApp(name: "Threads", bundleIDs: ["com.burbn.barcelona"]),
        DistractionApp(name: "Reddit", bundleIDs: ["com.reddit.Reddit"]),
        DistractionApp(name: "Snapchat", bundleIDs: ["com.toyopagroup.picaboo"]),
        DistractionApp(name: "Pinterest", bundleIDs: ["pinterest"]),
        DistractionApp(name: "Twitch", bundleIDs: ["tv.twitch"]),
        DistractionApp(name: "Netflix", bundleIDs: ["com.netflix.Netflix"]),
        DistractionApp(name: "WhatsApp", bundleIDs: ["net.whatsapp.WhatsApp"]),
    ])

    /// Ajustes shows the list as names, and apps outside the standard list as their bundle IDs (only those parse
    /// back): «TikTok, Instagram, com.ejemplo.app».
    public var text: String {
        apps.map { app in Self.standard.apps.contains(app) ? app.name : app.bundleIDs.joined(separator: ", ") }.joined(separator: ", ")
    }

    /// Ajustes: names from the standard list or bundle IDs, separated by commas or new lines. An unknown name is
    /// refused (only its bundle ID can be recognised on the Mac or the iPhone).
    public static func parse(_ text: String) -> Result<DistractionList, DistractionListError> {
        var apps: [DistractionApp] = []
        for raw in text.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" }) {
            let word = raw.trimmingCharacters(in: .whitespaces)
            guard !word.isEmpty else { continue }
            let entry: DistractionApp
            if let known = standard.apps.first(where: { $0.name.lowercased() == word.lowercased() }) { entry = known }
            else if word.contains("."), !word.contains(" ") {
                entry = standard.app(word) ?? DistractionApp(name: UsageNames.name(bundleID: word, appName: nil, list: DistractionList(apps: [])), bundleIDs: [word])
            } else { return .failure(DistractionListError(word: word)) }
            if !apps.contains(entry) { apps.append(entry) }
        }
        return .success(DistractionList(apps: apps))
    }

    /// The list entry for a recorded bundle ID; Catalyst copies on the Mac («maccatalyst.…») match their iPhone ID.
    public func app(_ bundleID: String) -> DistractionApp? {
        let key = UsageNames.canonical(bundleID)
        return apps.first { $0.bundleIDs.contains { UsageNames.canonical($0) == key } }
    }
}

public struct DistractionListError: Error, Equatable, Sendable {
    public var word: String
    public init(word: String) { self.word = word }
    public var message: String { "No conozco «\(word)»: escribe su bundle ID (com.ejemplo.app)." }
}

/// Display names for recorded apps. iPhone usage carries only the bundle ID, so known apps get their own name and
/// the rest the last readable part of the ID («es.lacaixa.mobile.imaginBank» → «imaginBank»).
public enum UsageNames {
    static let known: [String: String] = [
        "net.whatsapp.WhatsApp": "WhatsApp", "com.apple.mobilesafari": "Safari", "com.apple.MobileSMS": "Mensajes",
        "com.apple.mobilemail": "Mail", "com.google.Gmail": "Gmail", "com.apple.camera": "Cámara",
        "com.apple.mobileslideshow": "Fotos", "com.spotify.client": "Spotify", "com.apple.Music": "Música",
        "com.apple.springboard.today-view": "Pantalla de inicio", "com.apple.springboard": "Pantalla de inicio",
        "com.apple.mobilephone": "Teléfono", "com.apple.Preferences": "Ajustes", "com.apple.mobilecal": "Calendario",
        "com.apple.reminders": "Recordatorios", "com.apple.mobilenotes": "Notas", "ph.telegra.Telegraph": "Telegram",
        "com.google.chrome.ios": "Chrome", "com.todoist.ios": "Todoist", "notion.id": "Notion",
    ]

    /// Intervals recorded without their app's name take the name another interval of the same app has, so one app
    /// never shows under two names («t3code» and «T3 Code»).
    public static func named(_ intervals: [UsageInterval]) -> [UsageInterval] {
        var names: [String: String] = [:]
        for interval in intervals { if let name = interval.appName, !name.isEmpty { names[canonical(interval.bundleID)] = name } }
        return intervals.map { interval in
            guard interval.appName?.isEmpty ?? true, let name = names[canonical(interval.bundleID)] else { return interval }
            var named = interval; named.appName = name; return named
        }
    }

    public static func canonical(_ bundleID: String) -> String {
        bundleID.hasPrefix("maccatalyst.") ? String(bundleID.dropFirst("maccatalyst.".count)) : bundleID
    }

    public static func name(bundleID: String, appName: String?, list: DistractionList = .standard) -> String {
        if let entry = list.app(bundleID) ?? DistractionList.standard.app(bundleID) { return entry.name }
        if let appName, !appName.isEmpty { return appName }
        if let value = known[canonical(bundleID)] { return value }
        let parts = canonical(bundleID).split(separator: ".").map(String.init)
        let skip: Set<String> = ["com", "net", "org", "es", "io", "app", "ios", "iphone", "mobile", "apple", "google", "client"]
        return parts.last { !skip.contains($0.lowercased()) && !$0.isEmpty } ?? bundleID
    }
}

/// What happened inside some spans of time (a session's worked segments, or a block): time per app on the Mac and
/// the iPhone, and the distraction in it. Where Mac and iPhone overlap the iPhone wins, so nothing counts twice.
public struct DistractionReport: Equatable, Sendable {
    public struct App: Equatable, Sendable {
        public var name: String
        public var seconds: TimeInterval
        public var iPhone: Bool
        public var distraction: Bool
        public init(name: String, seconds: TimeInterval, iPhone: Bool, distraction: Bool) {
            self.name = name; self.seconds = seconds; self.iPhone = iPhone; self.distraction = distraction
        }
    }
    /// Longest first; ties by name.
    public var apps: [App]
    /// Merged distraction time, sorted (for painting).
    public var spans: [DateInterval]
    /// One distraction use: an app (per device) at its own merged hours inside the window.
    public struct Use: Equatable, Sendable {
        public var name: String
        public var start: Date
        public var end: Date
        public var iPhone: Bool
        public init(name: String, start: Date, end: Date, iPhone: Bool) { self.name = name; self.start = start; self.end = end; self.iPhone = iPhone }
    }
    /// Every distraction use, by start: what «N distracciones en foco» counts and the block's card lists.
    public var uses: [Use]
    public var distracted: TimeInterval
    /// The spans' own length («de 60 min»).
    public var total: TimeInterval

    /// `allowed`: bundle IDs that are not a distraction here (the block's «Permitir aquí»). `deep == false` (a
    /// shallow block) names the apps but marks nothing as distraction.
    public init(spans windows: [DateInterval], intervals: [UsageInterval], list: DistractionList = .standard,
                allowed: Set<String> = [], deep: Bool = true) {
        let window = Spans.union(windows.map { Span(start: $0.start, end: $0.end) })
        let allowedKeys = Set(allowed.map(UsageNames.canonical))
        func clipped(_ interval: UsageInterval) -> [Span] {
            window.compactMap { part in
                let start = max(part.start, interval.start), end = min(part.end, interval.end)
                return end > start ? Span(start: start, end: end) : nil
            }
        }
        let relevant = intervals.filter { interval in window.contains { $0.start < interval.end && interval.start < $0.end } }
        let iphone = Spans.union(relevant.filter { $0.device == .iphone }.flatMap(clipped))
        var byApp: [String: App] = [:], order: [String] = [], distraction: [Span] = [], used: [String: [Span]] = [:]
        for interval in relevant {
            var pieces = Spans.union(clipped(interval))
            if interval.device == .mac { pieces = Spans.subtract(pieces, iphone) }
            let seconds = Spans.total(pieces)
            guard seconds > 0 else { continue }
            let entry = list.app(interval.bundleID)
            let distracting = deep && entry != nil && !allowedKeys.contains(UsageNames.canonical(interval.bundleID))
                && !(entry?.bundleIDs.contains { allowedKeys.contains(UsageNames.canonical($0)) } ?? false)
            if distracting { distraction += pieces }
            let name = UsageNames.name(bundleID: interval.bundleID, appName: interval.appName, list: list)
            let key = name + (interval.device == .iphone ? "|iphone" : "|mac")
            if distracting { used[key, default: []] += pieces }
            if byApp[key] == nil { order.append(key); byApp[key] = App(name: name, seconds: 0, iPhone: interval.device == .iphone, distraction: distracting) }
            byApp[key]!.seconds += seconds
            byApp[key]!.distraction = byApp[key]!.distraction || distracting
        }
        let merged = Spans.union(distraction)
        // The same app on both devices sums into one name; per-device pieces were already exclusive.
        var joined: [String: App] = [:]
        for key in order {
            let app = byApp[key]!
            if var existing = joined[app.name] {
                existing.seconds += app.seconds; existing.iPhone = existing.iPhone || app.iPhone
                existing.distraction = existing.distraction || app.distraction; joined[app.name] = existing
            } else { joined[app.name] = app }
        }
        apps = joined.values.sorted { $0.seconds != $1.seconds ? $0.seconds > $1.seconds : $0.name < $1.name }
        spans = merged.map { DateInterval(start: $0.start, end: $0.end) }
        uses = used.flatMap { key, pieces in
            Spans.union(pieces).map { Use(name: String(key.dropLast(key.hasSuffix("|iphone") ? 7 : 4)), start: $0.start, end: $0.end, iPhone: key.hasSuffix("|iphone")) }
        }.sorted { $0.start != $1.start ? $0.start < $1.start : $0.name < $1.name }
        distracted = Spans.total(merged)
        total = Spans.total(window)
    }

    /// Distraction names, longest first: «TikTok/Instagram».
    public var distractionNames: [String] { apps.filter(\.distraction).map(\.name) }

    /// «25 de 60 min en TikTok/Instagram»; nil without distraction (rounded to whole minutes, at least 1).
    public var summary: String? {
        guard distracted >= 30 else { return nil }
        let names = distractionNames.prefix(2).joined(separator: "/") + (distractionNames.count > 2 ? "…" : "")
        return "\(max(1, Int((distracted / 60).rounded()))) de \(Int((total / 60).rounded())) min en " + names
    }
}

/// When to show «TikTok · 2 min» during a deep session (Rize's threshold rule): once the distraction since the
/// session started, or since the last alert/answer, reaches `threshold`. Nothing alerts in shallow sessions.
public struct DistractionAlert: Equatable, Sendable {
    /// The app with most distraction in the window.
    public var name: String
    public var seconds: TimeInterval
    public var iPhone: Bool
    /// End of the newest distraction counted: iPhone use arrives late (Screen Time sync), so the alert says when.
    public var latest: Date
    /// Every bundle ID of the alerted app («Permitir aquí» allows all of them for the block).
    public var bundleIDs: [String]

    public static let threshold: TimeInterval = 90

    public static func due(since: Date, now: Date, intervals: [UsageInterval], list: DistractionList = .standard,
                           allowed: Set<String> = [], threshold: TimeInterval = Self.threshold) -> DistractionAlert? {
        guard now > since else { return nil }
        return due(spans: [DateInterval(start: since, end: now)], now: now, intervals: intervals, list: list, allowed: allowed, threshold: threshold)
    }

    /// `spans`: the session's worked segments since the last alert (pauses never count).
    public static func due(spans: [DateInterval], now: Date, intervals: [UsageInterval], list: DistractionList = .standard,
                           allowed: Set<String> = [], threshold: TimeInterval = Self.threshold) -> DistractionAlert? {
        let report = DistractionReport(spans: spans, intervals: intervals, list: list, allowed: allowed)
        guard report.distracted >= threshold, let top = report.apps.first(where: \.distraction) else { return nil }
        let latest = report.spans.map(\.end).max() ?? now
        let entry = list.apps.first { $0.name == top.name }
        return DistractionAlert(name: top.name, seconds: report.distracted, iPhone: top.iPhone, latest: latest,
                                bundleIDs: entry?.bundleIDs ?? [])
    }

    /// «TikTok · 2 min», «iPhone · TikTok · 3 min · hace 12 min» when the use is not current.
    public func text(now: Date) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        let ago = Int(now.timeIntervalSince(latest) / 60)
        return (iPhone ? "iPhone · " : "") + name + " · \(minutes) min" + (ago >= 3 ? " · hace \(ago) min" : "")
    }
}

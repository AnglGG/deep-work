import CaptureDomain
import Foundation

/// Reads with the Mac's `CaptureParser`. The only file that knows it.
public struct CaptureParserReader: CaptureReading {
    public init() {}
    public func read(_ text: String, now: Date, calendar: Calendar, projects: [String]) -> Understanding {
        let here = CaptureDestination(id: "phone", label: "iPhone", repeats: true)
        let parse = CaptureParser.parse(text, context: CaptureContext(now: now, calendar: calendar, projects: projects.map { CaptureProject(name: $0, destination: here) }, defaultDestination: here))
        func done(_ title: String, _ target: CaptureTarget) -> Understanding {
            Understanding(title: title.prefix(1).uppercased() + title.dropFirst(), project: parse.project?.name ?? "", target: target, parts: parse.understood, notice: parse.notice)
        }
        switch parse.intent {
        case .createTask(let task): var what = done(task.title, .list(task.day.flatMap { Day($0) })); what.repeats = task.repeats; return what
        case .createBlock(let block): return done(block.title, .calendar(Day(block.day)!, minutes: Self.minutes(block.time)!, duration: block.durationMinutes))
        case .createBirthday(let birthday): return done(birthday.title, .remember(Day(birthday.day)!))
        case .search(let query): return done(query, .list(nil)) // There is no search here: nothing written is lost.
        case .none: return done("", .nothing)
        }
    }
    static func minutes(_ text: String) -> Int? { let p = text.split(separator: ":").compactMap { Int($0) }; return p.count == 2 ? p[0] * 60 + p[1] : nil }
}

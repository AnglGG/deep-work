import Foundation

/// A calendar day in Deep Work's local time zone, written `YYYY-MM-DD` on the wire.
public struct MCPDate: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int, month: Int, day: Int

    public init?(year: Int, month: Int, day: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let components = DateComponents(year: year, month: month, day: day)
        guard (1...9999).contains(year), components.isValidDate(in: calendar) else { return nil }
        self.year = year; self.month = month; self.day = day
    }

    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard text.utf8.count == 10, parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        self.init(year: year, month: month, day: day)
    }

    public init(_ date: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        year = parts.year!; month = parts.month!; day = parts.day!
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public static func < (a: MCPDate, b: MCPDate) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }
}

/// A local wall-clock time `HH:mm`; `24:00` is only valid as the end of a block.
public struct MCPTime: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let minutes: Int

    public init?(minutes: Int) {
        guard (0...1440).contains(minutes) else { return nil }
        self.minutes = minutes
    }

    public init?(_ text: String) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard text.utf8.count == 5, parts.count == 2, parts.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let hour = Int(parts[0]), let minute = Int(parts[1]), minute < 60, hour < 24 || (hour == 24 && minute == 0) else { return nil }
        self.init(minutes: hour * 60 + minute)
    }

    public var description: String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
    public static func < (a: MCPTime, b: MCPTime) -> Bool { a.minutes < b.minutes }
}

/// What an agent may read about one day. Task notes, window titles and files are never part of it.
public struct MCPDay: Equatable, Sendable {
    public var tasks: [MCPTask], blocks: [MCPBlock], events: [MCPEvent], routines: [MCPRoutine], sessions: [MCPSession]

    public init(tasks: [MCPTask] = [], blocks: [MCPBlock] = [], events: [MCPEvent] = [],
                routines: [MCPRoutine] = [], sessions: [MCPSession] = []) {
        self.tasks = tasks; self.blocks = blocks; self.events = events; self.routines = routines; self.sessions = sessions
    }
}

public struct MCPTask: Equatable, Sendable {
    public var id: String, title: String, source: String, project: String?, due: MCPDate?, estimateMinutes: Int?, completed: Bool
    public init(id: String, title: String, source: String, project: String? = nil, due: MCPDate? = nil,
                estimateMinutes: Int? = nil, completed: Bool = false) {
        self.id = id; self.title = title; self.source = source; self.project = project
        self.due = due; self.estimateMinutes = estimateMinutes; self.completed = completed
    }
}

/// A planned block (plan = border in the UI).
public struct MCPBlock: Equatable, Sendable {
    public var id: String, title: String, start: Date, end: Date, taskID: String?
    public init(id: String, title: String, start: Date, end: Date, taskID: String? = nil) {
        self.id = id; self.title = title; self.start = start; self.end = end; self.taskID = taskID
    }
}

/// A calendar event owned by someone else; read only.
public struct MCPEvent: Equatable, Sendable {
    public var id: String, title: String, start: Date, end: Date, calendar: String, allDay: Bool
    public init(id: String, title: String, start: Date, end: Date, calendar: String, allDay: Bool = false) {
        self.id = id; self.title = title; self.start = start; self.end = end; self.calendar = calendar; self.allDay = allDay
    }
}

/// A recurring routine occurrence; read only.
public struct MCPRoutine: Equatable, Sendable {
    public var id: String, title: String, start: Date, end: Date
    public init(id: String, title: String, start: Date, end: Date) {
        self.id = id; self.title = title; self.start = start; self.end = end
    }
}

/// A session that really happened (real = fill in the UI).
public struct MCPSession: Equatable, Sendable {
    public var id: String, title: String, start: Date, end: Date, taskID: String?, blockID: String?
    public init(id: String, title: String, start: Date, end: Date, taskID: String? = nil, blockID: String? = nil) {
        self.id = id; self.title = title; self.start = start; self.end = end; self.taskID = taskID; self.blockID = blockID
    }
}

/// A change an agent asks for. Deep Work shows it in its proposal list; nothing happens until Ángel confirms.
/// There is deliberately no delete, archive or complete case.
public enum MCPTaskChange: Equatable, Sendable {
    case create(title: String, due: MCPDate?, estimateMinutes: Int?, project: String?)
    case move(taskID: String, date: MCPDate, time: MCPTime?)
    case postpone(taskID: String, date: MCPDate)
}

public struct MCPPlannedBlock: Equatable, Sendable {
    public var title: String, start: MCPTime, end: MCPTime, taskID: String?
    public init(title: String, start: MCPTime, end: MCPTime, taskID: String? = nil) {
        self.title = title; self.start = start; self.end = end; self.taskID = taskID
    }
}

public struct MCPProposal: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case tasks([MCPTaskChange])
        case plan(date: MCPDate, blocks: [MCPPlannedBlock])
    }
    public let id: UUID, receivedAt: Date, summary: String?, content: Content
    public init(id: UUID, receivedAt: Date, summary: String?, content: Content) {
        self.id = id; self.receivedAt = receivedAt; self.summary = summary; self.content = content
    }
}

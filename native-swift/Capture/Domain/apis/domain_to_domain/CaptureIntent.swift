import Foundation

/// Where a new task is written: an origin chosen by the coordinator (for example "Todoist", "Notion Budgy").
public struct CaptureDestination: Hashable {
    public var id: String
    /// Origin name shown as text next to the task.
    public var label: String
    public init(id: String, label: String) { self.id = id; self.label = label }
}

public struct CaptureProject: Hashable {
    public var name: String
    public var destination: CaptureDestination
    /// Where inside the destination its tasks go (a Todoist project id, a Notion project value); nil: the default list.
    public var place: String?
    public init(name: String, destination: CaptureDestination, place: String? = nil) {
        self.name = name; self.destination = destination; self.place = place
    }
    /// What «#» completes to: the name without spaces or symbols («CutMax + Budky» → «CutMaxBudky»), which the parser matches exactly.
    public var tag: String { name.filter { $0.isLetter || $0.isNumber } }
}

/// Everything the parser reads besides the text: the local clock and the known projects.
public struct CaptureContext {
    public var now: Date
    public var calendar: Calendar
    /// One per project, its usual list; the order of the panel's project picker.
    public var projects: [CaptureProject]
    public var defaultDestination: CaptureDestination
    /// Every list a project can be saved in, its usual one first (same name as in `projects`); a project missing here
    /// has only its entry in `projects`.
    public var targets: [String: [CaptureProject]]
    public init(now: Date, calendar: Calendar, projects: [CaptureProject], defaultDestination: CaptureDestination,
                targets: [String: [CaptureProject]] = [:]) {
        self.now = now; self.calendar = calendar; self.projects = projects; self.defaultDestination = defaultDestination
        self.targets = targets
    }
    /// The lists `project` can be saved in, its usual one first.
    public func targets(of project: CaptureProject) -> [CaptureProject] {
        let more = targets[project.name] ?? []
        return more.contains(project) ? more : [project] + more
    }
}

/// A task to create in its origin. `day` and `time` use the TaskDue formats ("yyyy-MM-dd", "HH:mm").
public struct CaptureTask: Hashable {
    public var title: String
    public var project: CaptureProject?
    public var destination: CaptureDestination
    public var day: String?
    public var time: String?
    public var durationMinutes: Int?
    /// 1 (most urgent) … 3; nil is no priority (Todoist's 4).
    public var priority: Int?
    public init(title: String, project: CaptureProject? = nil, destination: CaptureDestination, day: String? = nil,
                time: String? = nil, durationMinutes: Int? = nil, priority: Int? = nil) {
        self.title = title; self.project = project; self.destination = destination
        self.day = day; self.time = time; self.durationMinutes = durationMinutes; self.priority = priority
    }
}

/// A calendar block to create directly in Google Calendar from ⌘K («bloque Revisar PR mañana 10:00 1h» or «bloque Standup 10:00-10:30»).
public struct CaptureBlock: Hashable {
    public var title: String
    /// Local day ("yyyy-MM-dd"); nil defaults to today (or next free slot).
    public var day: String?
    /// Start time ("HH:mm"); nil lets the organizer place it on the next free slot.
    public var time: String?
    public var durationMinutes: Int
    public var allDay: Bool
    public init(title: String, day: String? = nil, time: String? = nil, durationMinutes: Int = 60, allDay: Bool = false) {
        self.title = title; self.day = day; self.time = time; self.durationMinutes = durationMinutes; self.allDay = allDay
    }
}

public enum CaptureIntent: Hashable {
    /// Nothing to do yet; `CaptureParse.problem` says what is missing, if anything.
    case none
    case createTask(CaptureTask)
    case createRoutine(RoutineDraft)
    case createBlock(CaptureBlock)
    case search(String)
}

/// One piece the parser recognised, for the preview chips.
public enum CaptureDetail: Hashable {
    case day(String)
    case time(String)
    case duration(Int, assumed: Bool)
    case project(CaptureProject)
    case unknownProject(String)
    case recurrence(RoutineRecurrence)
    case block
    case allDay
    case search
}

public struct CaptureParse: Hashable {
    public var intent: CaptureIntent
    /// In reading order.
    public var details: [CaptureDetail]
    /// Why the text cannot be created yet (Spanish, shown to the user).
    public var problem: String?
    /// Text left after removing what was recognised; also the query for search results while creating.
    public var title: String
}

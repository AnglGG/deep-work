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
    public init(name: String, destination: CaptureDestination) { self.name = name; self.destination = destination }
}

/// Everything the parser reads besides the text: the local clock and the known projects.
public struct CaptureContext {
    public var now: Date
    public var calendar: Calendar
    public var projects: [CaptureProject]
    public var defaultDestination: CaptureDestination
    public init(now: Date, calendar: Calendar, projects: [CaptureProject], defaultDestination: CaptureDestination) {
        self.now = now; self.calendar = calendar; self.projects = projects; self.defaultDestination = defaultDestination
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
    public init(title: String, project: CaptureProject? = nil, destination: CaptureDestination, day: String? = nil,
                time: String? = nil, durationMinutes: Int? = nil) {
        self.title = title; self.project = project; self.destination = destination
        self.day = day; self.time = time; self.durationMinutes = durationMinutes
    }
}

public enum CaptureIntent: Hashable {
    /// Nothing to do yet; `CaptureParse.problem` says what is missing, if anything.
    case none
    case createTask(CaptureTask)
    case createRoutine(RoutineDraft)
    case search(String)
    case ask(String)
}

/// One piece the parser recognised, for the preview chips.
public enum CaptureDetail: Hashable {
    case day(String)
    case time(String)
    case duration(Int, assumed: Bool)
    case project(CaptureProject)
    case unknownProject(String)
    case recurrence(RoutineRecurrence)
    case question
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

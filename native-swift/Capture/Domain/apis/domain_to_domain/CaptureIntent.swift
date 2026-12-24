import Foundation

/// Where a new task is written: an origin chosen by the coordinator (for example "Todoist", "Notion Bazar").
public struct CaptureDestination: Hashable {
    public var id: String
    /// Origin name shown as text next to the task.
    public var label: String
    /// Whether it can keep a task's date. If not, it is not read out of the text: it stays written in the title, so
    /// nothing typed is lost.
    public var keepsDates: Bool
    /// Whether a task made in it can come back by itself.
    public var repeats: Bool
    public init(id: String, label: String, keepsDates: Bool = true, repeats: Bool = false) {
        self.id = id; self.label = label; self.keepsDates = keepsDates; self.repeats = repeats
    }
}

public struct CaptureProject: Hashable {
    public var name: String
    public var destination: CaptureDestination
    /// Where inside the destination its tasks go (a Todoist project id, a Notion project value); nil: the default list.
    public var place: String?
    public init(name: String, destination: CaptureDestination, place: String? = nil) {
        self.name = name; self.destination = destination; self.place = place
    }
    /// What «#» completes to: the name without spaces or symbols («Tienda + Estudio» → «TiendaEstudio»), which the parser matches exactly.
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
    /// Whether birthdays can be kept as a yearly reminder; without it one is a task with its date.
    public var birthdays = true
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

/// The page, file or message in front when the capture opened. `url` is already clean (`TaskLink.clean`).
public struct CaptureLink: Hashable, Sendable {
    public var url: String, title: String
    public init(url: String, title: String) { self.url = url; self.title = title }
}

/// A task to create in its origin; `day` is "yyyy-MM-dd".
public struct CaptureTask: Hashable {
    public var title: String
    public var project: CaptureProject?
    public var destination: CaptureDestination
    public var day: String?
    /// How often it comes back, from `day` on: «FREQ=WEEKLY;BYDAY=MO».
    public var repeats: String?
    /// 1 (most urgent) … 3; nil is no priority (Todoist's 4).
    public var priority: Int?
    /// Saved in the task's notes.
    public var link: CaptureLink?
    public init(title: String, project: CaptureProject? = nil, destination: CaptureDestination, day: String? = nil,
                priority: Int? = nil, repeats: String? = nil) {
        self.title = title; self.project = project; self.destination = destination
        self.day = day; self.priority = priority; self.repeats = repeats
    }
}

/// A calendar block: what carries an hour. `day` is "yyyy-MM-dd" and `time` "HH:mm", both local.
public struct CaptureBlock: Hashable {
    public var title: String
    public var day: String
    public var time: String
    public var durationMinutes: Int
    /// Saved in the event's description.
    public var link: CaptureLink?
    public init(title: String, day: String, time: String, durationMinutes: Int = 60) {
        self.title = title; self.day = day; self.time = time; self.durationMinutes = durationMinutes
    }
}

/// «Cumpleaños de Luis el 14 de marzo»: a yearly reminder («Que no se te olvide»). `day` is its next date.
public struct CaptureBirthday: Hashable {
    public var title: String
    public var day: String
    public init(title: String, day: String) { self.title = title; self.day = day }
}

public enum CaptureIntent: Hashable {
    /// Nothing to do yet: no text, or no title left (`CaptureParse.notice` says what is missing).
    case none
    case createTask(CaptureTask)
    case createBlock(CaptureBlock)
    case createBirthday(CaptureBirthday)
    case search(String)
}

public struct CaptureParse: Hashable {
    public var intent: CaptureIntent
    /// The «#project» named in the text.
    public var project: CaptureProject?
    /// What was understood, as ranges (UTF-16) of the text exactly as it was given: the field lights them up.
    public var understood: [NSRange] = []
    /// Said before saving (Spanish): what is missing, or what stays written because it was not clear or cannot be kept.
    public var notice: String?
}

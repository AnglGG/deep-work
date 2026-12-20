import AppKit

public enum TasksUI {
    /// Pasteboard type of a dragged task row; the string is the task's local id (`TaskItem.id`).
    public static let dragType = NSPasteboard.PasteboardType("local.angel.deepwork.task-id")
}

/// The column's tabs go by state, not by day: what is for now, what is still unsorted, what is not yet (a later day,
/// waiting for someone or Algún día) and everything open.
public enum TaskTab: String, CaseIterable {
    case now, inbox, later, all
    public var title: String {
        switch self {
        case .now: "Ahora"
        case .inbox: "Bandeja"
        case .later: "Todavía no"
        case .all: "Todo"
        }
    }
}

/// Write state of a task as the composition derives it from its confirmed units.
public enum TaskRowState: Hashable {
    /// Not confirmed by the origin yet (also while waiting for a retry).
    case pending
    case failed(String)
    /// Shows «Quedarme con esta» (`onKeepMine`).
    case conflict
    /// «No se puede deshacer: cambió en Todoist».
    case undoRefused
}

/// A day's load: minutes planned against free minutes left in the calendar.
public struct TaskCapacity: Hashable {
    public var committedMinutes: Int
    public var freeMinutes: Int
    /// The filtered projects' label: the planned figure reads «3 h 20 de Budgy y Universidad».
    public var scope: String?
    /// What the committed tasks still need outside their future blocks; above `freeMinutes` the load reads «N de más».
    /// nil: unknown, and the load only compares planned and free.
    public var unplacedMinutes: Int?
    /// With a day's list («Hoy»): what its open tasks still need; the load then reads «X h en Hoy · Y h libres».
    public var todayMinutes: Int?
    /// Remaining minutes in today's work blocks: shown when tasks carry no estimates («2 h 30 en bloques · 4 h libres»).
    public var blocksMinutes: Int?
    public init(committedMinutes: Int, freeMinutes: Int, scope: String? = nil, unplacedMinutes: Int? = nil, todayMinutes: Int? = nil, blocksMinutes: Int? = nil) {
        self.committedMinutes = committedMinutes; self.freeMinutes = freeMinutes; self.scope = scope
        self.unplacedMinutes = unplacedMinutes; self.todayMinutes = todayMinutes; self.blocksMinutes = blocksMinutes
    }
}

/// A project as the column shows it: its name and logo (nil: its initial on a grey square).
public struct TaskProject: Equatable {
    public var name: String
    public var logo: NSImage?
    public init(name: String, logo: NSImage? = nil) { self.name = name; self.logo = logo }
}

/// Projects of the column (Proyectos): the ordered list, each task's project, the filter and grouping. An empty
/// filter shows every project; a filter keeps only its projects' tasks (Hoy, Mañana and Bandeja alike).
public struct TaskProjects: Equatable {
    public var list: [TaskProject]
    /// Task id → project name; a task without an entry has no project.
    public var of: [String: String]
    public var filter: Set<String>
    public var grouped: Bool
    /// Projects listed first (CutMax, Budky): their tasks go before others of the same day and time.
    public var first: Set<String>
    public init(list: [TaskProject] = [], of: [String: String] = [:], filter: Set<String> = [], grouped: Bool = false, first: Set<String> = []) {
        self.list = list; self.of = of; self.filter = filter; self.grouped = grouped; self.first = first
    }
    /// Whether a task belongs to a project listed first.
    public func isFirst(_ id: String) -> Bool { of[id].map(first.contains) == true }
    public func project(_ id: String) -> TaskProject? {
        guard let name = of[id] else { return nil }
        return list.first { $0.name == name } ?? TaskProject(name: name)
    }
    /// Whether a task stays visible under the filter.
    public func shows(_ id: String) -> Bool { filter.isEmpty || of[id].map(filter.contains) == true }
    /// «Todos los proyectos», «Budgy», «Budgy y Universidad», «Budgy, CutMax y 2 más».
    public var label: String {
        let names = list.map(\.name).filter(filter.contains)
        switch names.count {
        case 0: return "Todos los proyectos"
        case 1: return names[0]
        case 2: return names[0] + " y " + names[1]
        default: return names[0] + ", " + names[1] + " y \(names.count - 2) más"
        }
    }
    /// Plain click: only that project. ⌘-click: add or remove it. Clicking the only selected one shows all again.
    public static func toggled(_ filter: Set<String>, _ name: String, adding: Bool) -> Set<String> {
        if adding { return filter.contains(name) ? filter.subtracting([name]) : filter.union([name]) }
        return filter == [name] ? [] : [name]
    }
}

extension TaskProject {
    /// The logo in a square of `rect` with its corner `radius` and the theme's thin ring; without a logo, the
    /// initial on the track colour.
    public func draw(in rect: NSRect, radius: CGFloat) {
        let shape = NSBezierPath(continuousRect: rect, radius: radius)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        if let logo, logo.size.width > 0, logo.size.height > 0 {
            // object-fit: cover.
            let scale = max(rect.width / logo.size.width, rect.height / logo.size.height)
            let size = NSSize(width: logo.size.width * scale, height: logo.size.height * scale)
            logo.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            Theme.track.setFill(); rect.fill()
            let font = NSFont.systemFont(ofSize: rect.height * 0.62, weight: .semibold)
            let initial = String(name.prefix(1)).uppercased() as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Theme.text2]
            let size = initial.size(withAttributes: attributes)
            initial.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attributes)
        }
        NSGraphicsContext.restoreGraphicsState()
        let ring = NSBezierPath(continuousRect: rect.insetBy(dx: -0.5, dy: -0.5), radius: radius + 0.5)
        ring.lineWidth = 1; Theme.logoRing.setStroke(); ring.stroke()
    }
}

import AppKit

public enum TasksUI {
    /// Pasteboard type of a dragged task row; the string is the task's local id (`TaskItem.id`).
    public static let dragType = NSPasteboard.PasteboardType("local.angel.deepwork.task-id")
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

/// A project as the column shows it: its name and logo (nil: its initial on a grey square).
public struct TaskProject: Equatable {
    public var name: String
    public var logo: NSImage?
    public init(name: String, logo: NSImage? = nil) { self.name = name; self.logo = logo }
}

/// A project a task can go to, and where that one keeps its tasks.
public struct TaskPlace: Equatable {
    public var project: TaskProject, detail: String, origin: TaskOrigin, place: String?
    public init(project: TaskProject, detail: String, origin: TaskOrigin, place: String?) { self.project = project; self.detail = detail; self.origin = origin; self.place = place }
}

/// The tasks, and what is missing of them: a few tasks of one origin say nothing of another that was never read.
public struct TaskList: Equatable {
    public enum Missing: Equatable {
        /// Which origins there are, or what they have, is not known yet.
        case unknown
        /// These could not be read, now or ever.
        case some([String])
        /// None could.
        case all
        case nothing
    }
    public var items: [TaskItem], missing: Missing
    public init(_ items: [TaskItem] = [], missing: Missing) { self.items = items; self.missing = missing }
    public static func read(_ items: [TaskItem]) -> TaskList { TaskList(items, missing: .nothing) }
    /// What a place with none of them to show can say. Only with every origin read is there really nothing.
    public func nothing(_ empty: String = "Nada pendiente") -> String? {
        switch missing {
        case .unknown: nil
        case let .some(names): "No se ha podido leer " + names.joined(separator: " ni ")
        case .all: "No se han podido leer tus tareas"
        case .nothing: empty
        }
    }
}

/// Projects of the column: the ordered list, each task's project and the filter (empty: every project).
public struct TaskProjects: Equatable {
    public var list: [TaskProject]
    /// Task id → project name; a task without an entry has no project.
    public var of: [String: String]
    public var filter: Set<String>
    /// Projects listed first (Tienda, Estudio): their tasks go before others of the same day, priority and hour.
    public var first: Set<String>
    public init(list: [TaskProject] = [], of: [String: String] = [:], filter: Set<String> = [], first: Set<String> = []) {
        self.list = list; self.of = of; self.filter = filter; self.first = first
    }
    public func isFirst(_ id: String) -> Bool { of[id].map(first.contains) == true }
    public func project(_ id: String) -> TaskProject? {
        guard let name = of[id] else { return nil }
        return list.first { $0.name == name } ?? TaskProject(name: name)
    }
    public func shows(_ id: String) -> Bool { filter.isEmpty || of[id].map(filter.contains) == true }
    /// «Todo», «Bazar», «Bazar y Universidad», «Bazar, Tienda y 2 más».
    public var label: String {
        let names = list.map(\.name).filter(filter.contains)
        switch names.count {
        case 0: return "Todo"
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

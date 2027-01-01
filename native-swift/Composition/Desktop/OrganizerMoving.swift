import TasksDomain
import TasksUI

/// Changing the project of a task from its row: the same projects the capture field offers, and where each one keeps its tasks.
extension DesktopOrganizer {
    /// Empty: it cannot go anywhere. Another service makes the task again, so what it would not keep (subtasks, a repetition, a date)
    /// leaves only the projects of its own.
    func places(for item: TaskItem) -> [TaskPlace] {
        // A subtask lives where its task does.
        guard item.parentID == nil else { return [] }
        let fixed = item.completed || item.repeats != nil || tasks.items.contains { $0.parentID == item.id }
        let own = catalog.project(item), (projects, targets) = captureTargets()
        return projects.compactMap { project -> TaskPlace? in
            let found = (targets[project.name] ?? [project]).compactMap { target in destination(id: target.destination.id).map { (target, $0.origin) } }
            // Of a project kept in several places, the one that is where the task is.
            guard let (target, origin) = found.first(where: { $0.1 == item.origin && $0.0.place != nil }) ?? found.first else { return nil }
            let mark = catalog.settings.list.first { $0.name == project.name }.flatMap { ProjectLogos.image($0, in: catalog.settings.list) }
            let place = TaskPlace(project: TaskProject(name: project.name, logo: mark), detail: target.destination.label.components(separatedBy: " · ").first ?? "", origin: origin, place: target.place)
            if project.name == own { return place }
            if origin == item.origin { return target.place == nil ? nil : place }
            return fixed || item.due != nil && !target.destination.keepsDates ? nil : place
        }
    }
    /// «Pasada a Tienda.»
    func moveNotice(_ changes: [TaskChange]) -> String? {
        guard let (to, place) = changes.lazy.compactMap({ change -> (TaskOrigin, String?)? in if case let .move(to, place) = change { (to, place) } else { nil } }).first else { return nil }
        let id = Self.destinationID(to), targets = captureTargets().targets
        let name = targets.first { $0.value.contains { $0.destination.id == id && $0.place == place } }?.key
        return "Pasada a \(name ?? OrganizerText.source(origin: to))."
    }
}

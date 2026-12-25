import Foundation

/// What a work block is called when nobody types a custom title: its single task, the project shared by all its tasks,
/// or «Bloque de trabajo». Shared between Mac and iPhone so both produce and recognize the exact same automatic name.
public enum BlockName {
    public static let fallback = "Bloque de trabajo"

    public static func automatic(_ tasks: [(title: String, project: String)]) -> String {
        if tasks.count == 1 {
            let title = tasks[0].title.trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? fallback : title
        }
        guard !tasks.isEmpty else { return fallback }
        let projects = Set(tasks.map { $0.project.trimmingCharacters(in: .whitespacesAndNewlines) })
        if projects.count == 1, let only = projects.first, !only.isEmpty { return only }
        return fallback
    }
}

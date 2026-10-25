import AppKit

final class AppearanceController {
    private let storage: any ShellAppearanceStorage
    private(set) var mode: ShellAppearance
    init(_ storage: any ShellAppearanceStorage) throws {
        self.storage = storage
        let value = try storage.load()["appearance"]
        if case .string(let raw) = value { mode = ShellAppearance(rawValue: raw) ?? .system }
        else { mode = .system }
    }
    func choose(_ value: ShellAppearance) throws {
        try storage.apply(AppearancePatch(["appearance": .string(value.rawValue)]))
        mode = value // Failed persistence never changes the visible choice.
    }
    func isDark(system: Bool) -> Bool { mode == .dark || mode == .system && system }
    var native: NSAppearance? {
        switch mode {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

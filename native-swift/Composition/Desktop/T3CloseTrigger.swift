import Foundation

/// When a session ends, asks the Deep Work ↔ T3 bridge (integrations/t3) to open its closing in T3, so the closing
/// does not depend on its panel being open. One short-lived process per finished session, never a resident agent.
///
/// The bridge writes the path of its launcher to `pointer` (a private folder, 0700) whenever it runs. Without that
/// file (bridge never used) nothing happens. The bridge applies Ángel's settings (automatic closing, minimum length,
/// pairing) and claims the session first, so a running panel and this trigger never open two closings.
enum T3CloseTrigger {
    static let pointer = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Deep Work T3/launcher")

    /// The launcher to run, only when the pointer and its target are this user's and not writable by others.
    static func launcher(pointer: URL = pointer) -> URL? {
        let manager = FileManager.default
        func safe(_ path: String, executable: Bool) -> Bool {
            guard let attributes = try? manager.attributesOfItem(atPath: path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  attributes[.ownerAccountName] as? String == NSUserName(),
                  let mode = (attributes[.posixPermissions] as? NSNumber)?.intValue, mode & 0o022 == 0 else { return false }
            return !executable || manager.isExecutableFile(atPath: path)
        }
        guard safe(pointer.path, executable: false), let data = try? Data(contentsOf: pointer), data.count < 4096,
              let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              text.hasPrefix("/") else { return nil }
        let target = URL(fileURLWithPath: text).resolvingSymlinksInPath()
        return safe(target.path, executable: true) ? target : nil
    }

    @discardableResult
    static func run(_ sessionID: String, pointer: URL = pointer) -> Process? {
        guard let launcher = launcher(pointer: pointer) else { return nil }
        let process = Process()
        process.executableURL = launcher
        process.arguments = ["auto-close", sessionID]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
            NSLog("DeepWork.T3CloseTrigger launch failed (code %ld)", (error as NSError).code)
            return nil
        }
        return process
    }
}

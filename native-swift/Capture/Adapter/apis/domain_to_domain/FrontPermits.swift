import AppKit
import ApplicationServices

/// One thing the capture can read, as Ajustes shows it.
public struct FrontSource: Hashable, Sendable {
    /// The app's bundle id, or `accessibility`.
    public var id: String, name: String, detail: String
    public init(id: String, name: String, detail: String = "") { self.id = id; self.name = name; self.detail = detail }
    public static let accessibility = "accessibility"
}
public enum FrontPermit: Equatable, Sendable {
    case allowed
    /// Never asked: macOS shows its question on `ask`.
    case askable
    /// Said no before: macOS does not ask again, only its Settings change it.
    case refused
    /// macOS only answers for an app that is open.
    case closed
}

/// The permissions behind `FrontPage`. Only `ask` makes macOS show a question, and only Ángel's press calls it. The checks
/// use their own: the real one is made by `OrganizerProduction` alone.
public protocol FrontPermitting: Sendable {
    /// What is installed and known how to read.
    func sources() -> [FrontSource]
    /// Off the main thread; it never makes macOS ask.
    func state(of id: String) async -> FrontPermit
    /// Makes macOS ask and waits for the answer.
    func ask(for id: String) async
    @MainActor func openSettings(for id: String)
}

public struct SystemFrontPermits: FrontPermitting {
    public init() {}

    public func sources() -> [FrontSource] {
        func name(_ bundle: String) -> String? {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
        }
        return Self.sources(named: name)
    }
    static func sources(named name: (String) -> String?) -> [FrontSource] {
        let events = (FrontPage.chromium.sorted() + ["com.apple.mail", "com.apple.finder"]).compactMap { id in name(id).map { FrontSource(id: id, name: $0) } }
        let browsers = FrontPage.gecko.sorted().compactMap(name)
        return events.sorted { $0.name < $1.name } + [FrontSource(id: FrontSource.accessibility, name: (browsers + ["archivos de otras apps"]).joined(separator: " y "),
            detail: "macOS lo llama Accesibilidad. Lee la ventana de delante.")]
    }

    public func state(of id: String) async -> FrontPermit {
        if id == FrontSource.accessibility { return AXIsProcessTrusted() ? .allowed : .askable }
        return await Self.automation(id, asking: false)
    }
    public func ask(for id: String) async {
        if id == FrontSource.accessibility { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary); return }
        _ = await Self.automation(id, asking: true)
    }
    @MainActor public func openSettings(for id: String) {
        let pane = id == FrontSource.accessibility ? "Privacy_Accessibility" : "Privacy_Automation"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane) { NSWorkspace.shared.open(url) }
    }

    private static func automation(_ bundle: String, asking: Bool) async -> FrontPermit {
        await withCheckedContinuation { next in
            // It may wait for Ángel's answer: never on the main thread.
            DispatchQueue.global(qos: .userInitiated).async {
                guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty else { next.resume(returning: .closed); return }
                let target = NSAppleEventDescriptor(bundleIdentifier: bundle)
                let status = withExtendedLifetime(target) { AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), asking) }
                next.resume(returning: permit(status))
            }
        }
    }
    static func permit(_ status: OSStatus) -> FrontPermit {
        switch status {
        case noErr: .allowed
        case OSStatus(errAEEventNotPermitted): .refused
        case OSStatus(procNotFound): .closed
        // -1744 (it would have to ask), or anything unexpected: asking is what clears it up.
        default: .askable
        }
    }
}

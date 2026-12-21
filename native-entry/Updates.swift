import AppKit
import Sparkle

/// When an update may move forward. A focus session (running or paused) blocks every automatic step:
/// no background check, no download, no relaunch. A check the user asks for still runs, but a relaunch
/// it leads to waits until the session ends. An update already downloaded only installs when the app quits.
enum UpdateGate {
    static func mayCheck(userInitiated: Bool, focusActive: Bool) -> Bool { userInitiated || !focusActive }
    static func mayRelaunch(focusActive: Bool) -> Bool { !focusActive }
    /// Channels Sparkle may offer: items without a channel are stable; nightly sees both.
    static func allowedChannels(_ channel: String) -> Set<String> { channel == "nightly" ? ["nightly"] : [] }
}

/// Sparkle 2 auto-updates for the production bundle (and the update probe that tests this file).
@MainActor final class AppUpdates: NSObject, SPUUpdaterDelegate {
    static let channelKey = "DeepWorkUpdateChannel"
    static let bundleKey = "DeepWorkUpdatesBundle"
    private let bundle: Bundle
    private let defaults: UserDefaults
    private let focusActive: () -> Bool
    private let log: (String) -> Void
    private var controller: SPUStandardUpdaterController?
    private var postponed: Timer?
    private var channelItems: [NSMenuItem] = []
    /// Notified of each step ("found 42", "ready-on-quit 42", "refused background"…), for logs and the probe.
    var onEvent: (String) -> Void = { _ in }

    init(bundle: Bundle = .main, defaults: UserDefaults = .standard, focusActive: @escaping () -> Bool,
         log: @escaping (String) -> Void = { NSLog("Deep Work updates: %@", $0) }) {
        self.bundle = bundle
        self.defaults = defaults
        self.focusActive = focusActive
        self.log = log
    }

    /// Only the bundle the release recipe built (verification copies change CFBundleIdentifier), only with a key and a feed.
    static func enabled(_ bundle: Bundle, environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        let info = bundle.infoDictionary ?? [:]
        guard let owner = info[bundleKey] as? String, owner == bundle.bundleIdentifier,
              (info["SUPublicEDKey"] as? String)?.isEmpty == false, (info["SUFeedURL"] as? String)?.isEmpty == false
        else { return false }
        return environment["DEEPWORK_DISABLE_UPDATES"] == nil
    }

    var channel: String {
        get { defaults.string(forKey: Self.channelKey) ?? bundle.object(forInfoDictionaryKey: Self.channelKey) as? String ?? "stable" }
        set {
            defaults.set(newValue, forKey: Self.channelKey)
            for item in channelItems { item.state = item.representedObject as? String == newValue ? .on : .off }
            controller?.updater.resetUpdateCycleAfterShortDelay()
        }
    }
    var updater: SPUUpdater? { controller?.updater }

    @discardableResult func start() -> Bool {
        guard controller == nil, Self.enabled(bundle) else { return false }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        do { try controller.updater.start() } catch { emit("start-failed \(error.localizedDescription)"); return false }
        // Install on quit without asking; Info.plist sets the same defaults for a first launch.
        controller.updater.automaticallyChecksForUpdates = true
        controller.updater.automaticallyDownloadsUpdates = true
        self.controller = controller
        emit("started \(channel)")
        return true
    }

    /// «Buscar actualizaciones…» and «Canal de actualizaciones» in the application menu.
    func installMenu(_ menu: NSMenu?) {
        guard let controller, let appMenu = menu?.items.first?.submenu else { return }
        let check = NSMenuItem(title: "Buscar actualizaciones…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        check.target = controller
        let channels = NSMenu(title: "Canal de actualizaciones")
        channelItems = [("stable", "Estable"), ("nightly", "Nightly")].map { value, title in
            let item = NSMenuItem(title: title, action: #selector(chooseChannel(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = value == channel ? .on : .off
            channels.addItem(item)
            return item
        }
        let parent = NSMenuItem(title: "Canal de actualizaciones", action: nil, keyEquivalent: "")
        parent.submenu = channels
        appMenu.insertItem(.separator(), at: min(1, appMenu.items.count))
        appMenu.insertItem(parent, at: min(1, appMenu.items.count))
        appMenu.insertItem(check, at: min(1, appMenu.items.count))
    }

    @objc private func chooseChannel(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? String { channel = value }
    }

    private func emit(_ event: String) { log(event); onEvent(event) }

    // MARK: SPUUpdaterDelegate

    func allowedChannels(for updater: SPUUpdater) -> Set<String> { UpdateGate.allowedChannels(channel) }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard !UpdateGate.mayCheck(userInitiated: updateCheck == .updates, focusActive: focusActive()) else { return }
        emit("refused check: focus session")
        throw NSError(domain: "DeepWorkUpdates", code: 1, userInfo: [NSLocalizedDescriptionKey: "Sesión de foco en marcha"])
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate updateItem: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        guard !UpdateGate.mayCheck(userInitiated: updateCheck == .updates, focusActive: focusActive()) else { return }
        emit("refused download \(updateItem.versionString): focus session")
        throw NSError(domain: "DeepWorkUpdates", code: 2, userInfo: [NSLocalizedDescriptionKey: "Sesión de foco en marcha"])
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { emit("found \(item.versionString) \(item.channel ?? "stable")") }
    func updaterDidNotFindUpdate(_ updater: SPUUpdater) { emit("up-to-date") }
    func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) { emit("downloaded \(item.versionString)") }
    func updater(_ updater: SPUUpdater, didExtractUpdate item: SUAppcastItem) { emit("verified \(item.versionString)") }
    func updater(_ updater: SPUUpdater, failedToDownloadUpdate item: SUAppcastItem, error: Error) { emit("download-failed \(error.localizedDescription)") }
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) { emit("aborted \(Self.describe(error))") }
    /// The message plus its causes (Sparkle wraps the useful one: an invalid feed signature, a network failure…).
    static func describe(_ error: Error) -> String {
        var parts: [String] = [], current: NSError? = error as NSError
        while let next = current {
            parts.append("\(next.localizedDescription) [\(next.domain) \(next.code)]")
            current = next.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return parts.joined(separator: " ← ")
    }

    /// Taking charge stops Sparkle from ever offering «Instalar y reiniciar»: the update installs when the app quits.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        emit("ready-on-quit \(item.versionString)")
        return true
    }

    /// A relaunch the user accepted waits for the session to end.
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem, untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        guard !UpdateGate.mayRelaunch(focusActive: focusActive()) else { return false }
        emit("relaunch postponed: focus session")
        postponed?.invalidate()
        postponed = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, UpdateGate.mayRelaunch(focusActive: self.focusActive()) else { return }
                timer.invalidate()
                self.postponed = nil
                installHandler()
            }
        }
        return true
    }
}

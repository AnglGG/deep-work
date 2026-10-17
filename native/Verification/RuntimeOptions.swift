import AppKit

struct RuntimeOptions {
    var stateDirectory: URL
    var activationPolicy: NSApplication.ActivationPolicy = .regular
    var outputMuted = false
    var statusItemVisible = true
    var windowPresentationAllowed = true
    var filePanelsAllowed = true
    var completionFeedbackAllowed = true
    var notchEnabled = true
    var frameAutosaveName = "DeepWorkMain"
    var appearance: NSAppearance?
    var calendarFixtureURL: URL?
    var youtubeStub: String?
}

@MainActor
struct NativeRuntime {
    let options: RuntimeOptions
    let verification: VerificationController?

    init(arguments: [String]) {
        var script: String?
        var directory: URL?
        if let index = arguments.firstIndex(of: "--verify") ?? arguments.firstIndex(of: "--youtube-live-test") ?? arguments.firstIndex(of: "--calendar-live-test"), arguments.count > index + 2 {
            script = arguments[index + 1]
            directory = URL(fileURLWithPath: arguments[index + 2], isDirectory: true)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var options = RuntimeOptions(stateDirectory: directory ?? support.appendingPathComponent("Deep Work", isDirectory: true))
        let liveNotch = script != nil && arguments.contains("--live-notch")
        let liveYouTube = arguments.contains("--youtube-live-test") && !arguments.contains("--verify")
        options.activationPolicy = script == nil ? .regular : (liveNotch ? .accessory : .prohibited)
        options.outputMuted = arguments.contains("--verify") && !liveNotch
        options.statusItemVisible = !options.outputMuted
        options.windowPresentationAllowed = script == nil
        options.filePanelsAllowed = script == nil
        options.completionFeedbackAllowed = script == nil
        options.notchEnabled = script == nil || liveNotch
        options.frameAutosaveName = script == nil ? "DeepWorkMain" : "DeepWorkVerification"
        if arguments.contains("--verify") {
            options.calendarFixtureURL = options.stateDirectory.appendingPathComponent("calendar-fake.json")
        }
        if let script, !liveYouTube {
            options.youtubeStub = (try? String(contentsOf: URL(fileURLWithPath: script).deletingLastPathComponent().appendingPathComponent("youtube-stub.js"), encoding: .utf8)) ?? "/* Missing offline fixture; never use network in verify. */"
        }
        if script != nil, let index = arguments.firstIndex(of: "--verify-theme"), arguments.count > index + 1 {
            options.appearance = NSAppearance(named: arguments[index + 1] == "light" ? .aqua : .darkAqua)
        }
        self.options = options
        verification = script.map { VerificationController(scriptPath: $0, directory: directory, enforceSilentOutput: options.outputMuted) }
    }

    static func runStandaloneMode(arguments: [String]) -> Bool {
        let renderer = VerificationController(scriptPath: nil, directory: nil, enforceSilentOutput: false)
        if let index = arguments.firstIndex(of: "--notch-snapshots"), arguments.count > index + 1 {
            NSApp.setActivationPolicy(.prohibited)
            renderer.renderNotchSnapshots(URL(fileURLWithPath: arguments[index + 1], isDirectory: true))
        }
        if let index = arguments.firstIndex(of: "--notch-demo"), arguments.count > index + 1 {
            renderer.runNotchDemo(URL(fileURLWithPath: arguments[index + 1], isDirectory: true))
            return true
        }
        return false
    }
}

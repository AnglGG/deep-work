import AppKit

struct RuntimeOptions {
    var launchStandaloneMode: () -> Bool = { false }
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


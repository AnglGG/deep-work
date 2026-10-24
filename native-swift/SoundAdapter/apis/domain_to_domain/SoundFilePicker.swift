import AppKit
import UniformTypeIdentifiers

@MainActor public protocol SoundFileChoosing {
    func choose(completion: @escaping ([URL]) -> Void)
}
@MainActor public final class SoundFilePicker: SoundFileChoosing {
    public init() {}
    // Composition calls this only from the user's import action, never during fixtures.
    public func choose(completion: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.begin { response in completion(response == .OK ? panel.urls : []) }
    }
}

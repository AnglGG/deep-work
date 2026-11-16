import AppKit

/// While macOS records the screen (⌘⇧5), its stop button lives in the menu bar and can land
/// next to the notch, under the wings. The notch hides until the recording UI quits.
extension SystemNotchSurface {
    static let screenCaptureBundle = "com.apple.screencaptureui"
    func observeScreenCapture() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            captureObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Self.screenCaptureBundle else { return }
                self?.setScreenCapture(name == NSWorkspace.didLaunchApplicationNotification)
            })
        }
        view.state.screenCapture = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == Self.screenCaptureBundle }
    }
    func setScreenCapture(_ active: Bool) {
        guard view.state.screenCapture != active else { return }
        view.state.screenCapture = active; update(view.state.presentation)
    }
}

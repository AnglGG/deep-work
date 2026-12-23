import AppKit

/// A menu item that runs a closure.
final class OrganizerMenuItem: NSMenuItem {
    var onRun: () -> Void
    init(_ title: String, run: @escaping () -> Void) {
        self.onRun = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { onRun() }
}

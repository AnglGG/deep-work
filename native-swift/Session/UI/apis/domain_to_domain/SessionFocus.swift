import AppKit

extension SessionScreen {
    public var needsPresentationPulse: Bool { completionExpires != nil && note.isHidden }
    public var protectsShortcuts: Bool { !note.isHidden }
    public func focusPrimaryControl() { window?.makeFirstResponder(buttons[reading.snapshot().active == nil ? "start" : "pause"]) }
}

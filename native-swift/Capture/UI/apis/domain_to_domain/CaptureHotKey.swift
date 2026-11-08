import AppKit
import Carbon

/// Global shortcut through Carbon `RegisterEventHotKey`: no Accessibility permission and no keyboard monitor.
/// The handler always runs on the main thread. Nothing is registered until `register()`.
public final class CaptureHotKey {
    public let keyCode: UInt32
    public let modifiers: UInt32
    public private(set) var isRegistered = false
    static let signature: OSType = 0x4457_4350 // "DWCP"
    private static var nextID: UInt32 = 1
    let id: UInt32
    private let handler: () -> Void
    private var hotKey: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?

    /// ⌥Space by default.
    public init(keyCode: UInt32 = UInt32(kVK_Space), modifiers: UInt32 = UInt32(optionKey), handler: @escaping () -> Void) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.handler = handler
        id = Self.nextID; Self.nextID += 1
    }

    deinit { unregister() }

    /// `noErr`, or Carbon's status (for example `eventHotKeyExistsErr` when the combination is taken).
    @discardableResult
    public func register() -> OSStatus {
        guard !isRegistered else { return noErr }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        var status = InstallEventHandler(GetApplicationEventTarget(), captureHotKeyPressed, 1, &type,
                                         Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        guard status == noErr else { return status }
        status = RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: Self.signature, id: id),
                                     GetApplicationEventTarget(), 0, &hotKey)
        guard status == noErr else { removeHandler(); return status }
        isRegistered = true
        return noErr
    }

    public func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil; isRegistered = false
        removeHandler()
    }

    private func removeHandler() { if let eventHandler { RemoveEventHandler(eventHandler) }; eventHandler = nil }

    func fire() {
        if Thread.isMainThread { handler() } else { DispatchQueue.main.async(execute: handler) }
    }
}

private func captureHotKeyPressed(_ call: EventHandlerCallRef?, _ event: EventRef?, _ owner: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event, let owner else { return OSStatus(eventNotHandledErr) }
    var pressed = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                   MemoryLayout<EventHotKeyID>.size, nil, &pressed)
    let hotKey = Unmanaged<CaptureHotKey>.fromOpaque(owner).takeUnretainedValue()
    guard status == noErr, pressed.signature == CaptureHotKey.signature, pressed.id == hotKey.id else { return OSStatus(eventNotHandledErr) }
    hotKey.fire()
    return noErr
}

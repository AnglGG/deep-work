import AppKit
import Carbon
@testable import CaptureUI

func hotKeyChecks(_ checks: Checks) throws {
    var fired: [Bool] = []
    let hotKey = CaptureHotKey { fired.append(Thread.isMainThread) }
    try checks.check("⌥Space by default and nothing registered on creation", hotKey.keyCode == UInt32(kVK_Space)
        && hotKey.modifiers == UInt32(optionKey) && !hotKey.isRegistered)
    // The only registration in the suite: register and release at once, without pressing keys.
    let status = hotKey.register()
    try checks.check("registers ⌥Space (status \(status))", status == noErr && hotKey.isRegistered)
    let second = CaptureHotKey {}
    let duplicate = second.register()
    try checks.check("a second registration of the same keys is refused (status \(duplicate))", duplicate == OSStatus(eventHotKeyExistsErr) && !second.isRegistered)
    hotKey.unregister()
    try checks.check("unregister releases it", !hotKey.isRegistered)
    hotKey.unregister()
    try checks.check("unregister twice is harmless", !hotKey.isRegistered && fired.isEmpty)
    // The handler path a Carbon press takes, called from a background thread: it lands on main.
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global().async { hotKey.fire(); done.signal() }
    done.wait()
    let deadline = Date().addingTimeInterval(2)
    while fired.isEmpty && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    try checks.check("handler runs on the main thread", fired == [true])
    try checks.check("no activation", !NSApp.isActive)
}

// Compiled with the real notch source by notch-updates.py. No visible windows or status items.
import AppKit
import SwiftUI
import Combine
import Darwin

@MainActor var notchTestMouse = NSPoint.zero

@MainActor
final class OffscreenPanel: NSPanel {
    var frontCalls = 0
    var frameCalls = 0
    var outCalls = 0
    var simulatedVisible = false
    override var isVisible: Bool { simulatedVisible }
    override func orderFrontRegardless() { frontCalls += 1; simulatedVisible = true }
    override func orderOut(_ sender: Any?) { outCalls += 1; simulatedVisible = false }
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        frameCalls += 1
        super.setFrame(frameRect, display: false)
    }
}

@main
struct NotchUpdates {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let controller = NotchController { _ in }
        controller.tracksMouse = false
        let panel = OffscreenPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: NotchView(model: controller.model, act: { _ in }))
        host.sizingOptions = []
        panel.contentView = host
        controller.panel = panel
        var payload: [String: Any] = ["phase": "running", "remaining": "18:24", "progress": 0.59,
            "objective": "Synthetic session", "worked": "26 min", "audio": true,
            "sound": "youtube", "trackName": "Fixture", "tracks": [["id": "1", "title": "Fixture"]]]
        func pump(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
        controller.update(NativeStatus(payload))
        pump(0.02)
        var publishes = 0
        let subscription = controller.model.objectWillChange.sink { publishes += 1 }
        let startFront = panel.frontCalls, startFrame = panel.frameCalls
        for _ in 0..<1000 { controller.update(NativeStatus(payload)) }
        let identical = publishes
        let redundantFront = panel.frontCalls - startFront, redundantFrame = panel.frameCalls - startFrame
        publishes = 0
        for i in 1...1000 {
            payload["progress"] = 0.59 + Double(i) / 100000
            controller.update(NativeStatus(payload))
        }
        let changing = publishes
        var checks: [String: Bool] = [
            "identicalStatusDoesNotPublish": identical == 0,
            "progressDoesNotInvalidateClock": changing == 0,
            "stablePanelIsNotReordered": redundantFront == 0,
            "stableGeometryIsNotSet": redundantFrame == 0,
        ]
        checks["progressMirrorStillUpdates"] = abs(controller.model.progress - 0.60) < 0.000001
        publishes = 0
        payload["phase"] = "paused"
        payload["progress"] = 0.61
        controller.update(NativeStatus(payload))
        checks["pausePublishesOnlyPhaseWithProgress"] = publishes == 1 && controller.model.phase == "paused"
        publishes = 0
        payload["phase"] = "running"
        payload["progress"] = 0.62
        controller.update(NativeStatus(payload))
        checks["resumePublishesOnlyPhaseWithProgress"] = publishes == 1 && controller.model.phase == "running"
        let geometry = NotchModel()
        geometry.notchWidth = 180
        geometry.phase = "running"
        geometry.shown = true
        checks["clockStaysRightOfHardwareNotch"] = geometry.collapsedOffset + geometry.collapsedSize.width / 2 - geometry.clockWidth == geometry.notchWidth / 2
        checks["noEmptyLeftWing"] = geometry.collapsedOffset - geometry.collapsedSize.width / 2 == -geometry.notchWidth / 2
        geometry.remaining = "1:00:00"
        checks["longClockKeepsHardwareAnchor"] = geometry.collapsedOffset + geometry.collapsedSize.width / 2 - geometry.clockWidth == geometry.notchWidth / 2
        geometry.notchWidth = 0
        checks["noNotchClockIsCentered"] = geometry.collapsedOffset == 0 && geometry.collapsedSize.width == geometry.clockWidth
        geometry.shown = false
        checks["hiddenCapsuleIsCentered"] = geometry.capsuleOffset == 0
        let lastRemaining = controller.model.remaining
        payload.removeValue(forKey: "remaining")
        controller.update(NativeStatus(payload))
        checks["missingClockPreservesValue"] = controller.model.remaining == lastRemaining
        let outsBeforeHide = panel.outCalls
        payload["phase"] = "ready"
        controller.update(NativeStatus(payload))
        pump(0.3)
        controller.update(NativeStatus(payload))
        pump(0.25)
        checks["repeatedHideDoesNotPostponeOrderOut"] = !panel.isVisible
        pump(0.3)
        checks["hideIsScheduledOnlyOnce"] = panel.outCalls - outsBeforeHide == 1
        payload["phase"] = "running"
        controller.update(NativeStatus(payload))
        pump(0.02)
        checks["reappearsAfterHide"] = panel.isVisible && controller.model.shown
        payload["phase"] = "ready"
        controller.update(NativeStatus(payload))
        payload["phase"] = "running"
        controller.update(NativeStatus(payload))
        pump(0.55)
        checks["reappearanceCancelsDelayedHide"] = panel.isVisible && controller.model.shown
        payload["phase"] = "ready"
        controller.update(NativeStatus(payload))
        pump(0.55)
        checks["hiddenStopsMouseTimer"] = controller.mouseTimer == nil
        payload["phase"] = "running"
        controller.update(NativeStatus(payload))
        pump(0.02)
        checks["showRestartsMouseTimer"] = controller.mouseTimer != nil
        let measured = NotchModel()
        if let screen = NotchController.targetScreen() {
            NotchController.measure(measured, on: screen)
            controller.model.notchHeight = 999
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
            checks["screenObserverRefreshesGeometry"] = controller.model.notchHeight == measured.notchHeight
        }
        if let screen = NotchController.targetScreen() {
            controller.tracksMouse = true
            notchTestMouse = NSPoint(x: screen.frame.midX, y: screen.frame.maxY - 5)
            controller.trackMouse()
            checks["hoverExpandsAndAcceptsClicks"] = controller.model.expanded && !panel.ignoresMouseEvents
            controller.model.menuTracking = true
            notchTestMouse.y = screen.frame.maxY - 500
            controller.trackMouse()
            checks["menuKeepsExpansion"] = controller.model.expanded
            controller.model.menuTracking = false
            controller.trackMouse()
            checks["leavingCollapsesAndPassesClicks"] = !controller.model.expanded && panel.ignoresMouseEvents
            controller.tracksMouse = false
        }
        controller.model.expanded = true
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: nil)
        checks["menuTrackingBegins"] = controller.model.menuTracking
        NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: nil)
        checks["menuTrackingEnds"] = !controller.model.menuTracking
        payload["phase"] = "finished"
        controller.update(NativeStatus(payload))
        checks["finishedCollapses"] = !controller.model.expanded
        // Changing data still reaches the real model, including stopwatch and audio consumers.
        payload.merge(["mode": "stopwatch", "remaining": "1:00:00", "volume": 72.0,
            "trackID": "2", "trackName": "Changed", "audioError": true]) { _, new in new }
        controller.update(NativeStatus(payload))
        checks["statusFieldsReachView"] = controller.model.mode == "stopwatch" && controller.model.remaining == "1:00:00"
            && controller.model.volume == 72 && controller.model.trackID == "2" && controller.model.audioError
        payload["phase"] = "ready"
        controller.update(NativeStatus(payload))
        pump(0.55)
        payload["phase"] = "running"
        controller.update(NativeStatus(payload))
        payload["phase"] = "ready"
        controller.update(NativeStatus(payload))
        pump(0.02)
        checks["queuedShowCannotReviveReady"] = !controller.model.shown
        pump(0.55)
        controller.enabled = false
        payload["phase"] = "running"
        controller.update(NativeStatus(payload))
        checks["disabledDoesNotShowOrTrack"] = !panel.isVisible && controller.mouseTimer == nil
        controller.enabled = true
        pump(0.02)
        checks["enableShowsLatestStatus"] = panel.isVisible && controller.model.shown
        let frameBeforeLongClock = panel.frame
        payload["remaining"] = String(repeating: "1", count: 28)
        controller.update(NativeStatus(payload))
        checks["longClockUpdatesGeometry"] = panel.frame.width > frameBeforeLongClock.width
        var result: [String: Any] = ["checks": checks, "identicalPublishes": identical,
            "changingProgressPublishes": changing, "redundantOrderFront": redundantFront, "redundantSetFrame": redundantFrame]
        if CommandLine.arguments.contains("--bench") {
            payload["phase"] = "running"
            payload["mode"] = "timer"
            payload["remaining"] = "18:59"
            payload["progress"] = 0.3
            controller.update(NativeStatus(payload))
            controller.model.expanded = CommandLine.arguments.contains("--expanded")
            pump(2)
            let start = Date()
            var usage = rusage(); getrusage(RUSAGE_SELF, &usage)
            func cpu(_ u: rusage) -> Double { Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
            let before = cpu(usage)
            var frames = 0, updates = 0
            while Date().timeIntervalSince(start) < 8 {
                let elapsed = Date().timeIntervalSince(start)
                if Int(elapsed * 5) > updates {
                    updates = Int(elapsed * 5)
                    payload["progress"] = 0.3 + elapsed / 1500
                    payload["remaining"] = "18:\(String(format: "%02d", 59 - Int(elapsed)))"
                    controller.update(NativeStatus(payload))
                }
                host.layoutSubtreeIfNeeded()
                // Offscreen hosts may suppress animation scheduling. Fixed render cadence is explicit.
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                }
                frames += 1
                pump(1.0 / 60)
            }
            getrusage(RUSAGE_SELF, &usage)
            result["cpuSeconds"] = cpu(usage) - before
            result["wallSeconds"] = Date().timeIntervalSince(start)
            result["renderedFrames"] = frames
            result["statusUpdates"] = updates
        }
        controller.stopMouseTracking()
        subscription.cancel()
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
        if !CommandLine.arguments.contains("--bench") && checks.values.contains(false) { exit(1) }
    }
}

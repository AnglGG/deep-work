import AppKit
import QuartzCore
import Sessions
import MotionSystem
@testable import SessionUI

/// Start/finish choreography and digit roll with motion forced on in an invisible fixture window.
func motionTransitionChecks(_ root: URL, _ checks: Checks) throws {
    let saved = MotionSystem.Motion.policy
    defer { MotionSystem.Motion.policy = saved }
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    let clock = Clock(), storage = Storage()
    let sessions = try makeSessions(storage: storage, clock: clock)
    let screen = try SessionScreen(commands: sessions, reading: sessions, dark: false, chrome: .shellOwned)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 660), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    window.contentView = screen; screen.frame.size = NSSize(width: 560, height: 660); screen.layoutSubtreeIfNeeded()
    func ghosts() -> Int { screen.subviews.filter { $0.identifier?.rawValue == "motion-ghost" }.count }
    func settle(_ seconds: Double) { CATransaction.flush(); RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
    /// Waits until `done` holds, at most the longest choreography (last row delay + smooth spring) plus a margin.
    let longest = SessionScreen.rowDelay(4) + MotionSpring.smooth.settlingDuration + 0.5
    @discardableResult func wait(_ done: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(longest)
        while !done() && Date() < deadline { settle(0.01) }
        return done()
    }
    func rollIdle() -> Bool { screen.dial.roll == nil && !screen.dial.rollClock.running }
    // A dial that has drawn nothing yet (its first refresh, even in a visible window) has nothing to roll from.
    let fresh = NativeDial(graphics: try DialGraphics()); fresh.frame = NSRect(x: 0, y: 0, width: 200, height: 200)
    screen.addSubview(fresh); fresh.clockText = "25:00"
    try checks.expect("A dial's first value appears in place, without rolling from its initial text", fresh.roll == nil && !fresh.rollClock.running)
    fresh.removeFromSuperview()
    /// Most layers blurring at the same moment in the choreography just added, read from the animations
    /// themselves (each blur lasts while its radius is above 0), so measuring waits for nothing.
    func peakBlurredLayers() -> Int {
        var spans: [(CFTimeInterval, CFTimeInterval)] = []
        func walk(_ layer: CALayer) {
            for key in layer.animationKeys() ?? [] {
                guard let animation = layer.animation(forKey: key) else { continue }
                let parts = (animation as? CAAnimationGroup)?.animations ?? [animation]
                guard let radius = parts.compactMap({ $0 as? CAPropertyAnimation }).first(where: { $0.keyPath?.hasSuffix("inputRadius") == true }) else { continue }
                let begin = animation.beginTime == 0 ? CACurrentMediaTime() : layer.convertTime(animation.beginTime, to: nil)
                var share = 1.0
                if let values = (radius as? CAKeyframeAnimation)?.values?.compactMap({ ($0 as? NSNumber)?.doubleValue }), values.count > 1 {
                    share = Double((values.lastIndex { $0 > 0.01 } ?? 0) + 1) / Double(values.count - 1)
                }
                spans.append((begin, begin + animation.duration * min(1, share)))
            }
            layer.sublayers?.forEach(walk)
        }
        if let layer = screen.layer { walk(layer) }
        return spans.map { span in spans.filter { $0.0 <= span.0 && span.0 < $0.1 }.count }.max() ?? 0
    }
    func entering(_ names: [String]) -> Bool { names.contains { screen.buttons[$0]?.layer?.animation(forKey: MotionSystem.Motion.revealKey) != nil } }

    screen.buttons["25"]!.performClick(nil); settle(0.5)
    let before = screen.dial.clockText
    screen.buttons["50"]!.performClick(nil)
    let roll = screen.dial.roll
    try checks.expect("Preset change rolls only the changed minute digits, starting from the drawn ones",
        before == "25:00" && screen.dial.clockText == "50:00" && roll.map { Set($0.cells.keys) } == [0, 1]
        && roll?.cells[0]?.first == DialScreen.Glyph(digit: 2, offset: 0, alpha: 1)
        && roll?.cells[0]?.last.map { $0.digit == 5 && $0.offset == NativeDial.rollTravel && $0.alpha == 0 } == true)
    try checks.expect("Digit roll settles and releases its clock", wait(rollIdle))

    // Retarget mid-roll: the drawn glyphs continue from where they are; unchanged targets keep rolling.
    // A frame is drawn, then the main thread is busy for 40 ms (ticks advance, nothing is drawn): the retarget
    // must start from the glyphs on screen, not from the later computed ones.
    screen.buttons["25"]!.performClick(nil)
    var five: DialScreen.Glyph?
    for _ in 0..<40 where five == nil {
        settle(0.005); screen.dial.display()
        five = screen.dial.drawnRoll?.cells[0]?.first { $0.alpha > 0.2 && $0.alpha < 0.95 }
    }
    Thread.sleep(forTimeInterval: 0.04)
    let computed = screen.dial.rollTracks[0]?.first { $0.digit == five?.digit }?.glyph(at: screen.dial.rollClock.now)
    let ninety = screen.buttons["90"]!
    ninety.sendAction(ninety.action, to: ninety.target) // no run-loop turn, so nothing is drawn in between
    let retarget = screen.dial.roll
    let continued = retarget?.cells[0]?.first { $0.digit == five?.digit }
    let continuesDrawn = five != nil && continued != nil && computed != nil && abs(computed!.offset - five!.offset) > 1
        && abs(five!.offset - continued!.offset) < 0.01 && abs(five!.alpha - continued!.alpha) < 0.01
        && retarget?.cells[0]?.contains { $0.digit == 9 } == true && retarget?.cells[1]?.contains { $0.digit == 0 } == true
    if !continuesDrawn { FileHandle.standardError.write("retarget drawn=\(String(describing: five)) computed=\(String(describing: computed)) cells=\(String(describing: retarget?.cells))\n".data(using: .utf8)!) }
    try checks.expect("Retargeted roll continues from the drawn glyphs without a jump", continuesDrawn)
    wait(rollIdle)
    // VoiceOver ±5 is direct manipulation, like the arrow keys: the value changes in place.
    let spoken = screen.dial.accessibilityPerformIncrement()
    try checks.expect("VoiceOver increment changes the digits in place, without a roll or the adjustment overlay",
        spoken && screen.dial.roll == nil && !screen.dial.adjusting)
    screen.dial.display() // the 95 is on screen before the next preset
    screen.buttons["90"]!.performClick(nil)
    try checks.expect("The in-place change is consumed once: the next preset rolls again", screen.dial.roll != nil)
    wait(rollIdle)
    // Reversing mid-roll: the leaving digit comes back from where it is drawn, never as a second copy.
    screen.buttons["50"]!.performClick(nil); settle(0.08); screen.dial.display()
    let leaving = screen.dial.drawnRoll?.cells[0]?.first { $0.digit == 9 }
    screen.buttons["90"]!.performClick(nil)
    let back = screen.dial.roll?.cells[0]?.filter { $0.digit == 9 } ?? []
    try checks.expect("A reversed roll brings the leaving digit back instead of a second copy",
        leaving != nil && back.count == 1 && abs(back[0].offset - leaving!.offset) < 0.01
        && screen.dial.rollTracks[0]?.first { $0.digit == 9 }?.entering == true)
    wait(rollIdle)
    screen.buttons["25"]!.performClick(nil)
    try checks.expect("A smaller value rolls in from above", screen.dial.roll?.cells[0]?.last.map { $0.digit == 2 && $0.offset < 0 } == true)
    wait(rollIdle)

    for mode in ["stopwatch", "timer"] {
        screen.buttons[mode]!.performClick(nil)
        try checks.expect("Switching to \(mode) changes the digits in place", screen.dial.roll == nil)
    }
    // Cost of one rolling frame through the real draw path (CPU digits texture + Metal), recorded as evidence.
    screen.buttons["90"]!.performClick(nil)
    var samples: [Double] = []
    for index in 0..<24 {
        screen.dial.advanceRoll(at: Double(index) / 60)
        let began = ProcessInfo.processInfo.systemUptime
        screen.dial.display()
        samples.append((ProcessInfo.processInfo.systemUptime - began) * 1000)
    }
    // The same rolling frames at the largest size the dial renders (2048 px: a full-screen window on Retina).
    var largest: [Double] = []
    for index in 0..<24 {
        screen.dial.advanceRoll(at: Double(index) / 60)
        let began = ProcessInfo.processInfo.systemUptime
        _ = try screen.dial.graphics.image(text: screen.dial.clockText, paused: false, running: false, angle: 0, held: false,
                                           pixelSize: 2048, roll: screen.dial.roll)
        largest.append((ProcessInfo.processInfo.systemUptime - began) * 1000)
    }
    // The CPU part of each frame (digits drawn into the display texture); the rest is upload, GPU and readback.
    var drawing: [Double] = []
    var canvas = [UInt8](repeating: 0, count: 1024 * 1024 * 4)
    for index in 0..<24 {
        screen.dial.advanceRoll(at: Double(index) / 60)
        let began = ProcessInfo.processInfo.systemUptime
        canvas.withUnsafeMutableBytes { DialScreen.draw(screen.dial.clockText, paused: false, running: false, editing: nil, roll: screen.dial.roll, into: $0) }
        drawing.append((ProcessInfo.processInfo.systemUptime - began) * 1000)
    }
    // What a rolling frame costs the main thread in a visible window at 2048 px: encoding only; the GPU wait and the
    // readback happen on Metal's completion thread (one frame in flight, so each waits for the previous one here).
    var encoding: [Double] = []
    for index in 0..<24 {
        screen.dial.advanceRoll(at: Double(index) / 60)
        var delivered = false
        let began = ProcessInfo.processInfo.systemUptime
        screen.dial.graphics.render(text: screen.dial.clockText, paused: false, running: false, angle: 0, held: false,
                                    pixelSize: 2048, roll: screen.dial.roll) { _ in delivered = true }
        encoding.append((ProcessInfo.processInfo.systemUptime - began) * 1000)
        let deadline = Date().addingTimeInterval(2)
        while !delivered, Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.002)) }
    }
    // Each arriving frame is then composed by the dial's draw on the main thread: its shadow and the new 2048 px image
    // drawn into the layer's backing store (a fresh image every frame, as when rolling; 2048 device pixels). The
    // backing store is in its window's colour space: Display P3 in the shell's main window (checked in the Shell
    // module), set here the same way. The dial decides its image's space from its window, and the measurement composes
    // that image into a bitmap in the window's own colour space, so it measures the path the app takes.
    let shellSpace = window.colorSpace
    window.colorSpace = .displayP3
    var composing: [Double] = []
    let composeContext = NSGraphicsContext(cgContext: CGContext(data: nil, width: 2048, height: 2048, bitsPerComponent: 8, bytesPerRow: 0,
        space: window.colorSpace!.cgColorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!,
        flipped: false)
    let rendersP3 = screen.dial.rendersDisplayP3
    let dialBounds = screen.dial.bounds
    composeContext.cgContext.scaleBy(x: 2048 / dialBounds.width, y: 2048 / dialBounds.height)
    for index in 0..<24 {
        screen.dial.advanceRoll(at: Double(index) / 60)
        let fresh = try screen.dial.graphics.image(text: screen.dial.clockText, paused: false, running: false, angle: 0, held: false,
                                                   pixelSize: 2048, roll: screen.dial.roll, displayP3: rendersP3)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = composeContext
        let began = ProcessInfo.processInfo.systemUptime
        SessionBackdrop.dialShadow(dialBounds)
        fresh.draw(in: dialBounds)
        composeContext.cgContext.flush()
        composing.append((ProcessInfo.processInfo.systemUptime - began) * 1000)
        NSGraphicsContext.restoreGraphicsState()
    }
    screen.dial.settleRoll()
    let sorted = samples.sorted(), median = sorted[sorted.count / 2], worst = sorted.last!
    let encodingMedian = encoding.sorted()[encoding.count / 2]
    let composingMedian = composing.sorted()[composing.count / 2]
    let large = largest.sorted(), largeMedian = large[large.count / 2]
    try JSONSerialization.data(withJSONObject: ["frames": samples.count, "medianMs": median, "worstMs": worst, "samplesMs": samples,
        "pixels2048MedianMs": largeMedian, "digitsDrawMedianMs": drawing.sorted()[drawing.count / 2], "pixels2048WorstMs": large.last!, "pixels2048SamplesMs": largest,
        "pixels2048EncodeMedianMs": encodingMedian, "pixels2048EncodeSamplesMs": encoding,
        "pixels2048ComposeMedianMs": composingMedian, "pixels2048ComposeWorstMs": composing.max()!, "pixels2048ComposeSamplesMs": composing,
        "pixels2048MainThreadMedianMs": encodingMedian + composingMedian],
        options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent("dial-roll-frames.json"))
    // Whole render times (GPU and readback included) depend on the GPU and the machine's load: recorded, not gated.
    // The main thread's share (encoding the frame, then composing it in the dial's draw) is what a visible window pays
    // per rolling frame, and it is gated at half a 60 Hz frame.
    try checks.expect("A rolling dial frame at full-screen Retina size costs the main thread under half a 60 Hz frame (median encode \(String(format: "%.2f", encodingMedian)) ms + compose \(String(format: "%.2f", composingMedian)) ms; whole render \(String(format: "%.2f", largeMedian)) ms)",
        rendersP3 && encodingMedian + composingMedian < 8.3)
    window.colorSpace = shellSpace
    // The Display P3 image is the same colour: converted back to sRGB it matches the usual render to within rounding.
    func srgbPixels(_ image: NSImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 600 * 600 * 4)
        bytes.withUnsafeMutableBytes { raw in
            let context = CGContext(data: raw.baseAddress, width: 600, height: 600, bitsPerComponent: 8, bytesPerRow: 2400,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image.cgImage(forProposedRect: nil, context: nil, hints: nil)!, in: CGRect(x: 0, y: 0, width: 600, height: 600))
        }
        return bytes
    }
    let usual = srgbPixels(try screen.dial.graphics.image(text: "45:00", paused: false, running: false, angle: 30, held: false))
    let viaP3 = srgbPixels(try screen.dial.graphics.image(text: "45:00", paused: false, running: false, angle: 30, held: false, displayP3: true))
    let colourError = zip(usual, viaP3).map { abs(Int($0) - Int($1)) }.max() ?? 255
    try checks.expect("The dial rendered in Display P3 shows the same colours as the usual render (largest difference \(colourError)/255)",
        colourError <= 3)
    // Rolling frames in a visible window render off the main thread, into recycled pixel buffers.
    let graphics = screen.dial.graphics
    func bitmap(_ image: NSImage?) -> Data? {
        image?.cgImage(forProposedRect: nil, context: nil, hints: nil)?.dataProvider?.data as Data?
    }
    var later: NSImage?, delivered = false
    graphics.render(text: "25:00", paused: false, running: false, angle: 0, held: false, pixelSize: 600, roll: nil) { later = $0; delivered = true }
    let deadline = Date().addingTimeInterval(2)
    while !delivered, Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    let onMain = try graphics.image(text: "25:00", paused: false, running: false, angle: 0, held: false, pixelSize: 600)
    try checks.expect("A dial frame rendered off the main thread is the same image as one rendered on it",
        delivered && bitmap(later) != nil && bitmap(later) == bitmap(onMain))
    later = nil
    let leasedBefore = graphics.pixels.leased
    autoreleasepool { for _ in 0..<5 { _ = try? graphics.image(text: "25:00", paused: false, running: false, angle: 0, held: false, pixelSize: 600) } }
    let leasedAfter = graphics.pixels.leased, kept = graphics.pixels.kept
    try checks.expect("Released dial images return their pixels for the next frames instead of allocating new ones (leased \(leasedBefore) → \(leasedAfter), kept \(kept))",
        leasedAfter == leasedBefore && kept > 0 && kept <= 3)
    screen.dial.renderInBackground = true
    screen.buttons["50"]!.performClick(nil); screen.dial.display()
    let shownBefore = screen.dial.imageKey
    let drawnBefore = screen.dial.drawnText, generationBefore = screen.dial.renderGeneration
    try checks.expect("A rolling frame is requested off the main thread and the previous frame stays shown meanwhile",
        screen.dial.rendering && screen.dial.imageKey == shownBefore && screen.dial.drawnText == drawnBefore)
    // Retargeted while that frame renders: the roll starts from what is shown, and the pending frame is dropped.
    screen.buttons["25"]!.performClick(nil)
    try checks.expect("A roll retargeted while a frame renders starts from the shown frame and drops the pending one",
        screen.dial.drawnText == drawnBefore && screen.dial.renderGeneration > generationBefore)
    // The roll settles before that frame arrives: the draw neither waits for the GPU nor shows the late frame.
    // It keeps the shown image, and the settled frame is drawn once nothing is in flight.
    screen.dial.settleRoll()
    let inFlight = screen.dial.rendering, generationAtSettle = screen.dial.renderGeneration
    let settleBegan = ProcessInfo.processInfo.systemUptime
    screen.dial.display()
    let settleDrawMs = (ProcessInfo.processInfo.systemUptime - settleBegan) * 1000
    try checks.expect("Settling while a rolling frame renders keeps the shown frame instead of waiting for the GPU (\(String(format: "%.2f", settleDrawMs)) ms, inFlight \(inFlight), same \(screen.dial.imageKey == shownBefore), gen \(generationAtSettle)→\(screen.dial.renderGeneration))",
        inFlight && screen.dial.imageKey == shownBefore && screen.dial.renderGeneration > generationAtSettle)
    let settleDeadline = Date().addingTimeInterval(2)
    while screen.dial.rendering, Date() < settleDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    screen.dial.display()
    let settledKey = screen.dial.imageKey
    try checks.expect("A rolling frame arriving after the roll settled is not shown; the settled frame is",
        inFlight && !screen.dial.rendering && settledKey != shownBefore && settledKey.hasSuffix("|")
        && screen.dial.drawnRoll == nil && screen.dial.roll == nil)
    // A rolling frame that arrived but has not been drawn yet is not what the user sees: a retarget in between
    // starts from the frame on screen, and the arrived one is dropped. (Simulated: in the app the next draw
    // usually comes first; a run loop here could draw it too.)
    screen.buttons["50"]!.performClick(nil)
    let onScreen = screen.dial.drawnText, onScreenRoll = screen.dial.drawnRoll
    let pendingImage = try graphics.image(text: "50:00", paused: false, running: false, angle: 0, held: false, pixelSize: 600)
    screen.dial.arrived = (pendingImage, "pending", "50:00", screen.dial.roll, screen.dial.renderGeneration)
    screen.buttons["90"]!.performClick(nil)
    let startedFromScreen = screen.dial.drawnText == onScreen && screen.dial.drawnRoll == onScreenRoll
    screen.dial.display()
    try checks.expect("A frame that arrived but was not drawn yet is neither counted as drawn nor shown after a retarget",
        startedFromScreen && screen.dial.arrived == nil && screen.dial.imageKey != "pending" && screen.dial.drawnText != "50:00")
    // Without a retarget, the arrived frame is what the next draw shows, and from then on it counts as drawn.
    screen.dial.arrived = (pendingImage, "pending", "50:00", screen.dial.roll, screen.dial.renderGeneration)
    screen.dial.display()
    try checks.expect("An arrived rolling frame counts as drawn once the next draw shows it",
        screen.dial.drawnText == "50:00" && screen.dial.arrived == nil)
    // The frame that ends a roll is rendered off the main thread too: the draw that follows the settle keeps the
    // rolling frame shown, and the settled frame replaces it when it arrives.
    screen.dial.settleRoll(); screen.dial.display()
    let keptRolling = screen.dial.imageKey == "pending"
    let quietDeadline = Date().addingTimeInterval(2)
    while screen.dial.rendering || screen.dial.arrived != nil || screen.dial.imageKey == "pending" || screen.dial.drawnRoll != nil,
          Date() < quietDeadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display()
    }
    try checks.expect("The frame ending a roll renders off the main thread and then replaces the rolling one",
        keptRolling && !screen.dial.rendering && screen.dial.imageKey.hasSuffix("|") && screen.dial.drawnRoll == nil
        && screen.dial.drawnText == screen.dial.clockText)
    // A roll cancelled (Reduce Motion, hidden) after showing a rolling frame, with the next one still on the GPU:
    // that frame shows a moment that is over and is never shown.
    screen.buttons["25"]!.performClick(nil); screen.dial.display()
    let cancelDeadline = Date().addingTimeInterval(2)
    while screen.dial.drawnRoll == nil, Date() < cancelDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display() }
    _ = screen.dial.advanceRoll(at: screen.dial.rollClock.now + 0.03); screen.dial.display()
    let shownRolling = screen.dial.drawnRoll != nil, onGPU = screen.dial.rendering
    let cancelledKey = screen.dial.imageKey
    screen.dial.settleRoll()
    while screen.dial.rendering, Date() < cancelDeadline.addingTimeInterval(2) { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    try checks.expect("A rolling frame still on the GPU when its roll is cancelled is never shown (shown \(shownRolling), on GPU \(onGPU))",
        shownRolling && onGPU && (screen.dial.arrived?.roll == nil)
        && (screen.dial.imageKey == cancelledKey || screen.dial.imageKey.hasSuffix("|")) && screen.dial.drawnRoll.map { _ in screen.dial.imageKey == cancelledKey } ?? true)
    // Hidden mid-roll (another tab): on reappearing, the first draw is already the settled frame, never a stale rolling one.
    screen.buttons[screen.dial.clockText.hasPrefix("50") ? "90" : "50"]!.performClick(nil); screen.dial.display()
    let hideDeadline = Date().addingTimeInterval(2)
    while screen.dial.drawnRoll == nil, Date() < hideDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display() }
    let rolledBeforeHiding = screen.dial.drawnRoll != nil
    screen.dial.isHidden = true
    while screen.dial.rendering, Date() < hideDeadline.addingTimeInterval(2) { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    screen.dial.isHidden = false
    screen.dial.display()
    try checks.expect("A dial hidden mid-roll shows its settled frame on the first draw after reappearing",
        rolledBeforeHiding && screen.dial.drawnRoll == nil && screen.dial.arrived == nil && screen.dial.imageKey.hasSuffix("|") && !screen.dial.rendering)
    // A discrete change right after an arrow key still rolls: the key changes in place for its own call only, and its
    // adjustment overlay, still shown, does not make the next change in place.
    let arrow = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
        context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 126)!
    screen.dial.keyDown(with: arrow); screen.dial.display()
    let arrowInPlace = screen.dial.roll == nil && screen.dial.adjusting && !screen.dial.changingInPlace
    screen.buttons[screen.dial.clockText.hasPrefix("25") ? "90" : "25"]!.performClick(nil)
    try checks.expect("A discrete change right after an arrow key rolls its digits, while the arrow itself changed in place",
        arrowInPlace && screen.dial.adjusting && screen.dial.roll != nil)
    screen.dial.adjustment(false)
    screen.dial.settleRoll(); screen.dial.display()
    // A VoiceOver change applies in place, and the discrete change that follows at once still rolls: the in-place
    // mark covers only the direct change's own call.
    _ = screen.dial.accessibilityPerformIncrement()
    let changedInPlace = screen.dial.roll == nil && !screen.dial.changingInPlace
    screen.dial.display()
    screen.buttons[screen.dial.clockText.hasPrefix("25") ? "90" : "25"]!.performClick(nil)
    try checks.expect("A preset clicked right after a VoiceOver change in place rolls its digits",
        changedInPlace && screen.dial.roll != nil)
    screen.dial.settleRoll(); screen.dial.display()
    // A roll whose final frame then fails off the main thread (a lasting GPU failure): reported once, not retried.
    screen.buttons["50"]!.performClick(nil); screen.dial.display()
    let failDeadline = Date().addingTimeInterval(3)
    while screen.dial.drawnRoll == nil, Date() < failDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display() }
    graphics.failsInBackground = true
    screen.dial.settleRoll()
    while screen.dial.renderingError == nil, Date() < failDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display() }
    let failedOnce = screen.dial.renderingError != nil && screen.dial.image == nil && screen.dial.drawnRoll == nil
    screen.dial.display()
    try checks.expect("A failed final frame off the main thread shows the dial's error and is not requested again",
        failedOnce && !screen.dial.rendering)
    // A rolling frame failing off the main thread is reported for the settled state too: the settled draw that
    // follows does not retry it on the main thread (which would wait for the GPU, and here would succeed).
    screen.dial.renderingError = nil; screen.dial.imageKey = ""; screen.dial.display()
    screen.buttons[screen.dial.clockText.hasPrefix("25") ? "90" : "25"]!.performClick(nil); screen.dial.display()
    while screen.dial.renderingError == nil, Date() < failDeadline.addingTimeInterval(2) { RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display() }
    let failedRolling = screen.dial.renderingError != nil
    screen.dial.display(); screen.dial.display()
    try checks.expect("A failed rolling frame off the main thread is not retried on the main thread",
        failedRolling && screen.dial.renderingError != nil && screen.dial.image == nil && !screen.dial.rendering)
    try checks.expect("The pixel pool keeps at most 16 MB idle (one 2048 px buffer, three window-sized ones)",
        DialPixelPool.keptBuffers(of: 2048 * 2048 * 4) == 1 && DialPixelPool.keptBuffers(of: 600 * 600 * 4) == 3)
    graphics.failsInBackground = false
    screen.dial.renderingError = nil; screen.dial.imageKey = ""; screen.dial.display()
    // A one-off failure of a rolling frame ends the roll and the settled frame is then tried, off the main thread:
    // with the GPU working again it is shown, and no error is reported for a state that never failed.
    graphics.failsOnceInBackground = true
    screen.buttons[screen.dial.clockText.hasPrefix("50") ? "25" : "50"]!.performClick(nil); screen.dial.display()
    let onceDeadline = Date().addingTimeInterval(3)
    while graphics.failsOnceInBackground || screen.dial.rendering || screen.dial.arrived != nil || screen.dial.drawnRoll != nil,
          Date() < onceDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display() }
    try checks.expect("A rolling frame failing once off the main thread settles the roll and shows the settled frame, without an error",
        !graphics.failsOnceInBackground && screen.dial.renderingError == nil && screen.dial.image != nil && screen.dial.roll == nil
        && screen.dial.imageKey.hasSuffix("|") && screen.dial.drawnText == screen.dial.clockText)
    screen.dial.display()
    // Grabbing the dial right after a rolling frame was shown: each direct change settles, and the settled frame on its
    // way must not be dropped by the next change, or the dial would look frozen for the whole drag.
    screen.buttons["90"]!.performClick(nil); screen.dial.display()
    let dragDeadline = Date().addingTimeInterval(3)
    while screen.dial.drawnRoll == nil, Date() < dragDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display() }
    let rolledBeforeDrag = screen.dial.drawnRoll != nil
    var followedDrag = false
    for _ in 0..<40 {
        // A change while the frame for the previous one is still on the GPU (changes faster than a render).
        // Up and back down, so the drag keeps the value (and its digit count) in range.
        _ = screen.dial.accessibilityPerformIncrement(); screen.dial.display()
        _ = screen.dial.accessibilityPerformDecrement()
        RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display()
        if screen.dial.drawnRoll == nil { followedDrag = true }
    }
    try checks.expect("Direct changes right after a roll show a settled frame during the drag, not the last rolling one",
        rolledBeforeDrag && followedDrag)
    let dragSettle = Date().addingTimeInterval(2)
    while screen.dial.rendering || screen.dial.arrived != nil || screen.dial.drawnText != screen.dial.clockText, Date() < dragSettle {
        RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display()
    }
    try checks.expect("After the drag the dial shows the final value, settled",
        screen.dial.drawnText == screen.dial.clockText && screen.dial.drawnRoll == nil && !screen.dial.rendering)
    // Grabbing the dial while the frame that ends a roll is still on the GPU: that settled frame is kept rather than
    // dropped (the dial still counts as ending its roll), so it shows settled digits next instead of holding the last
    // rolling frame until a render on the main thread.
    screen.buttons[screen.dial.clockText.hasPrefix("25") ? "90" : "25"]!.performClick(nil); screen.dial.display()
    let endingDeadline = Date().addingTimeInterval(3)
    while screen.dial.drawnRoll == nil, Date() < endingDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display() }
    while screen.dial.rendering, Date() < endingDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    screen.dial.settleRoll(); screen.dial.display()
    let endingInFlight = screen.dial.rendering && !screen.dial.renderingRoll
    let generationBeforeGrab = screen.dial.renderGeneration
    _ = screen.dial.accessibilityPerformIncrement(); screen.dial.display()
    let keptEnding = screen.dial.renderGeneration == generationBeforeGrab
    while screen.dial.rendering, Date() < endingDeadline.addingTimeInterval(2) { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    // The run loop may already have drawn it; either way no rolling frame is left to show.
    let adoptedEnding = screen.dial.arrived?.roll == nil
    screen.dial.display()
    _ = screen.dial.accessibilityPerformDecrement(); screen.dial.display()
    try checks.expect("A drag while the frame ending a roll is on the GPU keeps that settled frame (in flight \(endingInFlight), kept \(keptEnding), arrived \(adoptedEnding))",
        endingInFlight && keptEnding && adoptedEnding && screen.dial.drawnRoll == nil && !screen.dial.rendering)
    // A roll that ends on its own (last tick, then the clock stops) while a rolling frame is still on the GPU: that
    // frame shows a moment before the end and is dropped; the settled frame follows.
    // Driven by hand (clock stopped) so the moments are exact: a rolling frame shown, the next one on the GPU.
    screen.buttons[screen.dial.clockText.hasPrefix("50") ? "90" : "50"]!.performClick(nil)
    let rollStart = screen.dial.rollClock.now, rollBegan = screen.dial.roll != nil
    screen.dial.rollClock.cancel()
    let naturalDeadline = Date().addingTimeInterval(3)
    _ = screen.dial.advanceRoll(at: rollStart + 0.03); screen.dial.display()
    while screen.dial.drawnRoll == nil, Date() < naturalDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.002)); screen.dial.display() }
    while screen.dial.rendering, Date() < naturalDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.002)) }
    _ = screen.dial.advanceRoll(at: rollStart + 0.06); screen.dial.display()
    let rollingOnGPU = screen.dial.rendering && screen.dial.renderingRoll
    let generationAtEnd = screen.dial.renderGeneration
    // The last tick finds every track finished; then the clock's stop settles.
    _ = screen.dial.advanceRoll(at: rollStart + 10); screen.dial.settleRoll()
    let droppedAtEnd = screen.dial.renderGeneration > generationAtEnd
    var rollingShownAfterEnd = false
    while screen.dial.rendering || screen.dial.arrived != nil || screen.dial.drawnRoll != nil, Date() < naturalDeadline.addingTimeInterval(2) {
        RunLoop.current.run(until: Date().addingTimeInterval(0.002))
        if screen.dial.arrived?.roll != nil { rollingShownAfterEnd = true }
        screen.dial.display()
    }
    try checks.expect("A roll ending on its own drops the rolling frame still on the GPU and then shows the settled one (began \(rollBegan), on GPU \(rollingOnGPU), dropped \(droppedAtEnd), shown after \(rollingShownAfterEnd), drawn roll \(screen.dial.drawnRoll != nil), text \(screen.dial.drawnText ?? "-")/\(screen.dial.clockText))",
        rollingOnGPU && droppedAtEnd && !rollingShownAfterEnd && screen.dial.drawnRoll == nil && screen.dial.drawnText == screen.dial.clockText)
    // The dial's own Reduce Motion setting settles like the system one: no rolling frame stays as drawn.
    screen.buttons[screen.dial.clockText.hasPrefix("25") ? "90" : "25"]!.performClick(nil); screen.dial.display()
    let reduceDeadline = Date().addingTimeInterval(3)
    while screen.dial.drawnRoll == nil, Date() < reduceDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display() }
    let rolledBeforeReduce = screen.dial.drawnRoll != nil
    screen.dial.reduceMotion = true
    screen.dial.settleRoll()
    let forgotRoll = screen.dial.drawnRoll == nil
    screen.dial.reduceMotionOverride = nil
    while screen.dial.rendering, Date() < reduceDeadline.addingTimeInterval(2) { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    screen.dial.display()
    try checks.expect("The dial's own Reduce Motion setting forgets the drawn rolling frame when it settles",
        rolledBeforeReduce && forgotRoll)
    // Stress: rolling frames off the main thread interleaved with frames on it end with every buffer returned.
    // Images handed to AppKit are autoreleased; the app's run loop drains them every turn, so the check does too.
    // Two identical rounds: whatever the first leaves held (the shown image, AppKit's caches), the second adds at most
    // one image still waiting for a background pool to drain; a leak would add one buffer per frame (a dozen a round).
    func stressRound() {
        // Ends on 50, so the checks after it start from a value the next presets roll away from.
        for value in ["25", "50", "90", "25", "90", "50"] {
            autoreleasepool {
                screen.buttons[value]!.performClick(nil); screen.dial.display()
                _ = try? graphics.image(text: screen.dial.clockText, paused: false, running: false, angle: 0, held: false, pixelSize: 600)
                RunLoop.current.run(until: Date().addingTimeInterval(0.02)); screen.dial.display()
            }
        }
        autoreleasepool {
            screen.dial.settleRoll(); screen.dial.display()
            let stressDeadline = Date().addingTimeInterval(2)
            while screen.dial.rendering, Date() < stressDeadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
            screen.dial.display()
        }
        // A frame read back on Metal's completion thread is released when that thread drains its own pool.
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
    stressRound(); let leasedFirst = graphics.pixels.leased
    stressRound(); let leasedSecond = graphics.pixels.leased
    try checks.expect("Interleaved rolling and settled frames leave no render in flight and leak no pixel buffer (leased \(leasedFirst) → \(leasedSecond))",
        !screen.dial.rendering && screen.dial.roll == nil && leasedSecond <= leasedFirst + 1)
    screen.dial.renderInBackground = nil
    screen.dial.settleRoll()
    // Direct manipulation and editing change in place.
    screen.dial.edit(); screen.dial.editor.stringValue = "40"; screen.dial.display()
    screen.dial.finishEditing(restoreFocus: false)
    try checks.expect("Confirming an edited duration never replays the old digits", screen.dial.clockText == "40:00" && screen.dial.roll == nil)
    // Confirmed before the next frame is drawn (pasted and confirmed at once): still in place.
    screen.dial.edit(); screen.dial.editor.stringValue = "45"
    screen.dial.finishEditing(restoreFocus: false)
    try checks.expect("Confirming a duration before it is drawn changes it in place", screen.dial.clockText == "45:00" && screen.dial.roll == nil)
    screen.dial.display()
    // Confirming the same value changes nothing, so it cannot leave the next preset click unrolled.
    screen.dial.edit(); screen.dial.editor.stringValue = "45"
    screen.dial.finishEditing(restoreFocus: false)
    try checks.expect("An unchanged duration leaves no in-place mark behind", !screen.dial.changingInPlace)
    let right = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
        context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 124)!
    screen.dial.keyDown(with: right)
    try checks.expect("Arrow keys change digits in place", screen.dial.clockText != "40:00" && screen.dial.roll == nil)
    screen.dial.adjustment(false)
    screen.buttons["50"]!.performClick(nil); settle(0.05)
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in false }); settle(0.05)
    try checks.expect("Hiding the window mid-roll settles the digits and stops the clock", screen.dial.roll == nil && !screen.dial.rollClock.running)
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    screen.buttons["25"]!.performClick(nil); wait(rollIdle)
    let start = DialScreen.Roll(cells: [0: [.init(digit: 2, offset: 0, alpha: 1)], 1: [.init(digit: 5, offset: 0, alpha: 1)]])
    let end = DialScreen.Roll(cells: [0: [.init(digit: 5, offset: 0, alpha: 1)], 1: [.init(digit: 0, offset: 0, alpha: 1)]])
    try checks.expect("Roll frames start at the previous digits and end at the new ones",
        DialScreen.pixels("50:00", paused: false, running: false, editing: nil, roll: start) == DialScreen.pixels("25:00", paused: false, running: false, editing: nil)
        && DialScreen.pixels("50:00", paused: false, running: false, editing: nil, roll: end) == DialScreen.pixels("50:00", paused: false, running: false, editing: nil))
    // Mid-roll frame for visual review: both digits clipped to their own cells, seconds untouched.
    // Sampled from the real tracks 60 ms into a 25 → 50 roll (second cell one stagger behind).
    func cell(_ old: Int, _ new: Int, _ start: Double) -> [DialScreen.Glyph] {
        [DialRollTrack(digit: old, from: (0, 1), to: (-NativeDial.rollTravel, 0), start: start),
         DialRollTrack(digit: new, from: (NativeDial.rollTravel, 0), to: (0, 1), start: start)].map { $0.glyph(at: 0.06) }
    }
    var mid = DialScreen.pixels("50:00", paused: false, running: false, editing: nil, roll: DialScreen.Roll(cells: [
        0: cell(2, 5, 0), 1: cell(5, 0, NativeDial.rollStagger)]))
    let image = mid.withUnsafeMutableBytes { bytes in
        CGContext(data: bytes.baseAddress, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 4096,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent("dial-roll-mid.png"))
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { true }, visible: { _ in true })
    screen.buttons["90"]!.performClick(nil)
    try checks.expect("Reduce Motion changes digits in place", screen.dial.roll == nil && screen.dial.clockText == "90:00")
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })

    // Start in a visible window: the dial slides, and its new frame (a new state, often a new size) renders off the
    // main thread while the slide carries the previous image, so the click's first frame never waits for the GPU.
    screen.dial.renderInBackground = true
    screen.dial.display()
    let imageBeforeStart = screen.dial.imageKey
    screen.buttons["start"]!.performClick(nil)
    let slides = screen.dial.layer?.animation(forKey: MotionSystem.Motion.moveKey) != nil
    screen.dial.display()
    let offMainAtStart = screen.dial.rendering && screen.dial.imageKey == imageBeforeStart
    let glideDeadline = Date().addingTimeInterval(3)
    while screen.dial.rendering || screen.dial.arrived != nil, Date() < glideDeadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.005)); screen.dial.display()
    }
    try checks.expect("The dial's first frame after Start renders off the main thread while it slides (slides \(slides), off main \(offMainAtStart))",
        slides && offMainAtStart && screen.dial.imageKey != imageBeforeStart && screen.dial.renderingError == nil)
    screen.buttons["finish"]!.performClick(nil)
    wait { ghosts() == 0 && !entering(["start", "25"]) }
    screen.dial.renderInBackground = nil

    // The draw's decision, as a table: every state it can be in, without a view or Metal.
    typealias Step = NativeDial.FrameStep
    let table: [(String, Bool, Bool, Bool, NativeDial.FrameInFlight, Step)] = [
        ("a", false, false, true, .none, .markDrawn), ("a", true, false, true, .rolling, .wait),
        ("b", true, false, true, .none, .renderInBackground(.rolling)), ("b", false, true, true, .none, .renderInBackground(.ending)),
        ("b", true, false, true, .rolling, .wait), ("b", false, true, true, .ending, .wait),
        ("b", true, false, false, .none, .renderNow), ("b", false, false, true, .none, .renderNow),
        ("b", false, false, true, .rolling, .dropInFlight), ("b", false, false, true, .ending, .dropInFlight),
        ("b", true, false, false, .rolling, .dropInFlight)]
    // Gliding (Start, Finish): a changed frame renders off the main thread as an ending frame, one at a time.
    let gliding: [(String, Bool, NativeDial.FrameInFlight, Step)] = [
        ("b", true, .none, .renderInBackground(.ending)), ("b", true, .ending, .wait), ("b", true, .rolling, .wait),
        ("b", false, .none, .renderNow), ("a", true, .none, .markDrawn)]
    let wrongSteps = table.filter { NativeDial.step(wanted: $0.0, shown: "a", rolling: $0.1, ending: $0.2, background: $0.3, inFlight: $0.4) != $0.5 }
        + gliding.filter { NativeDial.step(wanted: $0.0, shown: "a", rolling: false, ending: false, gliding: true, background: $0.1, inFlight: $0.2) != $0.3 }
            .map { ($0.0, false, false, $0.1, $0.2, $0.3) }
    try checks.expect("The dial's draw decision follows its table: rolling and ending frames off the main thread one at a time, other changes at once (\(wrongSteps.count) wrong)",
        wrongSteps.isEmpty)
    // The render state's transitions on their own, without a view or Metal.
    let frameImage = NSImage(size: NSSize(width: 1, height: 1))
    let oneCell = DialScreen.Roll(cells: [0: [DialScreen.Glyph(digit: 5, offset: 3, alpha: 0.5)]])
    var frames = DialFrames()
    frames.shown(.success(frameImage), key: "a", text: "45:00", roll: nil)
    let started = frames.plan(key: "b", text: "50:00", roll: oneCell, ending: false, gliding: false, background: true)
    let waits = frames.plan(key: "c", text: "50:00", roll: oneCell, ending: false, gliding: false, background: true)
    let arrivedFrame = frames.completed(frameImage, started: 0, kind: .rolling, key: "b", text: "50:00", roll: oneCell)
    let heldUntilDraw = frames.imageKey == "a" && frames.drawnText == "45:00"
    frames.adoptArrived()
    try checks.expect("A rolling frame renders off the main thread one at a time and counts as drawn only once a draw adopts it",
        started == .renderInBackground(generation: 0, kind: .rolling) && waits == .drawShown && arrivedFrame == .arrived
        && heldUntilDraw && frames.imageKey == "b" && frames.drawnText == "50:00" && frames.drawnRoll == oneCell && frames.inFlight == .none)
    _ = frames.plan(key: "d", text: "55:00", roll: oneCell, ending: false, gliding: false, background: true)
    frames.supersede()
    let lateFrame = frames.completed(frameImage, started: 0, kind: .rolling, key: "d", text: "55:00", roll: oneCell)
    _ = frames.plan(key: "e", text: "55:00", roll: oneCell, ending: false, gliding: false, background: true)
    let rendered = frames.completed(frameImage, started: frames.generation, kind: .rolling, key: "e", text: "55:00", roll: oneCell)
    frames.supersede(dropArrived: true)
    try checks.expect("A frame from before a retarget is dropped, and settling forgets a frame waiting for a draw",
        lateFrame == .stale && rendered == .arrived && frames.arrived == nil && frames.imageKey == "b" && !frames.rollPending)
    _ = frames.plan(key: "f", text: "55:00", roll: oneCell, ending: false, gliding: false, background: true)
    let rollFailed = frames.completed(nil, started: frames.generation, kind: .rolling, key: "f", text: "55:00", roll: oneCell)
    frames.drawnRoll = nil; frames.retrySettled()
    let retried = frames.plan(key: "g", text: "55:00", roll: nil, ending: frames.drawnRoll != nil, gliding: false, background: true)
    let settledFailed = frames.completed(nil, started: frames.generation, kind: .ending, key: "g", text: "55:00", roll: nil)
    frames.failedSettled(key: "g", text: "55:00", error: DialGraphicsFailure.command)
    let keptFailure = frames.plan(key: "g", text: "55:00", roll: nil, ending: false, gliding: false, background: true)
    try checks.expect("A failed rolling frame retries the settled frame off the main thread; a failed settled frame is reported once",
        rollFailed == .rollingFailed && retried == .renderInBackground(generation: frames.generation, kind: .ending)
        && settledFailed == .settledFailed && frames.error != nil && frames.image == nil && keptFailure == .drawShown)
    _ = frames.plan(key: "h", text: "55:00", roll: oneCell, ending: false, gliding: false, background: true)
    let dragged = frames.plan(key: "i", text: "56:00", roll: nil, ending: false, gliding: false, background: false)
    let afterDrop = frames.completed(frameImage, started: frames.generation - 1, kind: .rolling, key: "h", text: "55:00", roll: oneCell)
    let drawnNow = frames.plan(key: "i", text: "56:00", roll: nil, ending: false, gliding: false, background: false)
    try checks.expect("A direct change drops the frame on the GPU and is drawn on the next draw, never behind it",
        dragged == .drawShown && afterDrop == .stale && drawnNow == .renderNow)
    let resizing = NativeDial(graphics: graphics)
    resizing.renderInBackground = false
    resizing.frame = NSRect(x: 0, y: 0, width: 300, height: 300)
    window.contentView?.addSubview(resizing)
    resizing.display()
    let smallKey = resizing.imageKey
    let settledAfterDraw = resizing.layer?.needsDisplay() == false
    resizing.setFrameSize(NSSize(width: 300, height: 300))
    let sameSizeQuiet = resizing.layer?.needsDisplay() == false
    resizing.setFrameSize(NSSize(width: 1000, height: 1000))
    let askedOnResize = resizing.layer?.needsDisplay() == true
    resizing.display()
    try checks.expect("A resized dial asks for a frame at its new pixel size instead of scaling the previous one",
        settledAfterDraw && sameSizeQuiet && askedOnResize && resizing.imageKey != smallKey
        && resizing.imageKey.hasPrefix("\(Int(ceil(1000 * (window.backingScaleFactor) / 64)) * 64)|"))
    resizing.removeFromSuperview()
    let dialBefore = screen.dial.frame
    screen.setObjective("Coreografía")
    // Main-thread work is its CPU time; wall time is recorded too but also counts preemption on a loaded machine.
    let clicked = ProcessInfo.processInfo.systemUptime, clickedCPU = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    screen.buttons["start"]!.performClick(nil)
    let startMs = (ProcessInfo.processInfo.systemUptime - clicked) * 1000
    let startCPUMs = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - clickedCPU) / 1_000_000
    let startBlurred = peakBlurredLayers()
    try JSONSerialization.data(withJSONObject: ["startClickWithChoreographyMs": startMs, "startClickMainThreadCPUMs": startCPUMs, "peakBlurredLayers": startBlurred], options: [.prettyPrinted])
        .write(to: root.appendingPathComponent("start-transition-latency.json"))
    try checks.expect("Start with its full choreography stays within two 60 Hz frames on the main thread", startCPUMs < 33)
    try checks.expect("Start never blurs more than 10 layers at once (within the 15-layer GPU case measured in swift-motion)", startBlurred > 0 && startBlurred <= 10)
    try checks.expect("Start dissolves departing preparation controls as inaccessible images", ghosts() >= 5
        && ["timer", "25", "start"].allSatisfy { screen.buttons[$0]!.isHidden })
    let arriving = ["pause", "finish"].compactMap { screen.buttons[$0]?.layer?.animation(forKey: MotionSystem.Motion.revealKey) }
    try checks.expect("Session controls enter after the dissolve without changing model opacity",
        arriving.count == 2 && arriving.allSatisfy { $0.beginTime > 0 } && ["pause", "finish"].allSatisfy { screen.buttons[$0]!.alphaValue == 1 && !screen.buttons[$0]!.isHidden })
    try checks.expect("Dial glides from its preparation frame when the layout moves it",
        screen.dial.frame == dialBefore || screen.dial.layer?.animation(forKey: MotionSystem.Motion.moveKey) != nil)
    let pause = screen.buttons["pause"]!
    CATransaction.flush()
    let hit = screen.hitTest(screen.convert(NSPoint(x: pause.frame.midX, y: pause.frame.midY), to: screen.superview))
    let now = ProcessInfo.processInfo.systemUptime
    try checks.expect("The second click of a double click on Empezar cannot land on the arriving Pausar, and moves no focus",
        hit === pause && screen.shield(hit, clickCount: 2, at: now) === screen.clickShield && !screen.clickShield.isAccessibilityElement()
        && screen.clickShield.frame == screen.bounds && screen.clickShield.hitTest(NSPoint(x: 10, y: 10)) == nil)
    try checks.expect("Single clicks, keyboard and VoiceOver reach an arriving control at once",
        screen.shield(hit, clickCount: 1, at: now) === pause
        && screen.shield(hit, clickCount: 2, at: now + SessionScreen.shieldWindow(NSEvent.doubleClickInterval) + 0.01) === pause)
    let pressPoint = screen.convert(NSPoint(x: pause.frame.midX, y: pause.frame.midY), to: screen.superview)
    func press(at point: NSPoint, in target: NSWindow?) -> NSEvent? {
        NSEvent.mouseEvent(with: .leftMouseDown, location: screen.superview!.convert(point, to: nil), modifierFlags: [],
            timestamp: now, windowNumber: target?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)
    }
    let otherWindow = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    try checks.expect("Only the hit test of the press itself is shielded: other points or windows are untouched",
        press(at: pressPoint, in: screen.window).map { screen.isPress($0, at: pressPoint) } == true
        && press(at: pressPoint, in: screen.window).map { screen.isPress($0, at: NSPoint(x: pressPoint.x + 40, y: pressPoint.y)) } == false
        && press(at: pressPoint, in: otherWindow).map { screen.isPress($0, at: pressPoint) } == false)
    try checks.expect("A slow double-click setting never shields longer than the arriving rows take to show",
        SessionScreen.shieldWindow(3) == SessionScreen.shieldLimit && SessionScreen.shieldWindow(0.3) == 0.3
        && SessionScreen.rowDelay(SessionScreen.preparationRows.count + 1) + 0.1 <= SessionScreen.shieldLimit)
    clock.now += 1000; screen.pulse()
    try checks.expect("Running clock never rolls", screen.dial.roll == nil)
    try checks.expect("Transition leaves no ghosts or filters behind", wait { ghosts() == 0 && !entering(["pause", "finish"])
        && ["pause", "finish"].allSatisfy { screen.buttons[$0]!.layer?.filters?.isEmpty != false } })

    let context = NSView(); context.setAccessibilityLabel("Contexto")
    screen.setPreparationContext(context, height: 40, hidden: true)
    let finishCPU = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), finishWall = ProcessInfo.processInfo.systemUptime
    screen.buttons["finish"]!.performClick(nil)
    let finishCPUMs = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - finishCPU) / 1_000_000
    let finishMs = (ProcessInfo.processInfo.systemUptime - finishWall) * 1000
    let finishBlurred = peakBlurredLayers()
    try JSONSerialization.data(withJSONObject: ["finishClickWithChoreographyMs": finishMs, "finishClickMainThreadCPUMs": finishCPUMs, "peakBlurredLayers": finishBlurred], options: [.prettyPrinted])
        .write(to: root.appendingPathComponent("finish-transition-latency.json"))
    try checks.expect("Finish with its full choreography stays within two 60 Hz frames on the main thread", finishCPUMs < 33)
    try checks.expect("Finish never blurs more than 10 layers at once (within the 15-layer GPU case measured in swift-motion)", finishBlurred > 0 && finishBlurred <= 10)
    screen.setPreparationContext(context, height: 40, hidden: false)
    try checks.expect("Preparation context shown after finishing enters with the presets",
        (context.layer?.animation(forKey: MotionSystem.Motion.revealKey)?.beginTime ?? 0) > 0)
    // Finish → Start before the context finishes entering: hiding it ends its entrance and blur at once.
    let midEntrance = context.layer?.animation(forKey: MotionSystem.Motion.revealKey) != nil
    screen.setPreparationContext(context, height: 40, hidden: true)
    try checks.expect("Hiding the context mid-entrance settles its motion and blur",
        midEntrance && context.layer?.animation(forKey: MotionSystem.Motion.revealKey) == nil && context.contentFilters.isEmpty)
    settle(0.02)
    screen.setPreparationContext(context, height: 40, hidden: false)
    try checks.expect("The context reveal is one-shot: a later show is not choreographed", context.layer?.animation(forKey: MotionSystem.Motion.revealKey) == nil)
    let returning = ["start", "undo"].compactMap { screen.buttons[$0]?.layer?.animation(forKey: MotionSystem.Motion.revealKey) }
    try checks.expect("Finish dissolves session controls and brings preparation and undo back by rows",
        ghosts() >= 2 && returning.count == 2 && returning[1].beginTime > returning[0].beginTime)
    wait { ghosts() == 0 && !entering(["start", "undo", "note"]) }
    let undoFrame = screen.buttons["undo"]!.frame
    screen.buttons["undo"]!.performClick(nil)
    try checks.expect("Deshacer and Nota dissolve when undo returns to the session",
        screen.subviews.contains { $0.identifier?.rawValue == "motion-ghost" && $0.frame == undoFrame })
    wait { ghosts() == 0 && !entering(["pause", "finish"]) }
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in false })
    screen.buttons["finish"]!.performClick(nil); settle(0.3)
    try checks.expect("Invisible screen changes state without choreography", ghosts() == 0)

    // The composition refreshes the context before the session: the real order must keep the choreography.
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    let real = NSView(); real.setAccessibilityLabel("Contexto real")
    screen.setPreparationContext(real, height: 40, hidden: false); real.layer?.removeAllAnimations(); settle(0.02)
    try sessions.start(objective: "Orden real")
    let ghostsBefore = ghosts()
    screen.setPreparationContext(real, height: 40, hidden: true)
    let contextLeft = ghosts() == ghostsBefore + 1
    screen.refresh()
    try checks.expect("Composition order: a context hidden just before the start refresh dissolves with the presets row",
        contextLeft && real.isHidden && screen.observedActiveID != nil)
    wait { ghosts() == 0 && !entering(["pause", "finish"]) }
    try sessions.finish()
    screen.setPreparationContext(real, height: 40, hidden: false)
    let notYet = real.layer?.animation(forKey: MotionSystem.Motion.revealKey) == nil
    screen.refresh()
    let presets = screen.buttons["25"]?.layer?.animation(forKey: MotionSystem.Motion.revealKey)?.beginTime ?? -1
    let shown = real.layer?.animation(forKey: MotionSystem.Motion.revealKey)?.beginTime ?? -2
    try checks.expect("Composition order: a context shown just before the finish refresh enters with the presets row",
        notYet && presets > 0 && abs(shown - presets) < 0.01)
    wait { ghosts() == 0 && !entering(["start", "25"]) }

    // Quick reversals: controls hidden while still entering end their entrance and blur at once.
    screen.buttons["start"]!.performClick(nil)
    screen.buttons["finish"]!.performClick(nil)
    try checks.expect("Finishing before the session controls finish entering settles them as they hide",
        ["pause", "finish"].allSatisfy { screen.buttons[$0]!.isHidden && screen.buttons[$0]!.layer?.animation(forKey: MotionSystem.Motion.revealKey) == nil
            && screen.buttons[$0]!.contentFilters.isEmpty })
    screen.buttons["stopwatch"]!.performClick(nil)
    try checks.expect("Switching to the stopwatch while presets enter settles the hidden presets",
        ["25", "50", "90", "edit"].allSatisfy { screen.buttons[$0]!.isHidden && screen.buttons[$0]!.layer?.animation(forKey: MotionSystem.Motion.revealKey) == nil
            && screen.buttons[$0]!.contentFilters.isEmpty })
    screen.buttons["timer"]!.performClick(nil)
    wait { ghosts() == 0 && !entering(["start", "25"]) }
    // Finishing while the preparation controls are still leaving: they come back from their drawn images at once,
    // instead of the images fading out while the controls enter again from transparent after their row delay.
    screen.buttons["start"]!.performClick(nil); settle(0.04)
    screen.buttons["finish"]!.performClick(nil)
    let returned = ["start", "25", "timer"].compactMap { screen.buttons[$0] }
    let fromDrawn = returned.map { (($0.layer?.animation(forKey: MotionSystem.Motion.fadeKey) as? CAAnimationGroup)?.animations?
        .compactMap { $0 as? CABasicAnimation }.first { $0.keyPath == "opacity" }?.fromValue as? NSNumber)?.floatValue ?? 0 }
    let leftImages = screen.subviews.filter { $0.identifier?.rawValue == "motion-ghost" }.map(\.frame)
    try checks.expect("Finishing while the preparation controls leave brings them back from their drawn images at once (\(fromDrawn))",
        returned.count == 3 && fromDrawn.allSatisfy { $0 > 0 } && !entering(["start", "25", "timer"])
        && returned.allSatisfy { button in !leftImages.contains(screen.convert(button.bounds, from: button)) })
    wait { ghosts() == 0 && !entering(["start", "25"]) }

    // The double-click shield is behaviour, not presentation: it holds with Reduce Motion (no entrance at all).
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { true }, visible: { _ in true })
    screen.buttons["start"]!.performClick(nil)
    let quiet = screen.buttons["pause"]!
    try checks.expect("Under Reduce Motion a double click on Empezar still cannot pause the session",
        quiet.layer?.animation(forKey: MotionSystem.Motion.revealKey) == nil
        && screen.shield(quiet, clickCount: 2, at: ProcessInfo.processInfo.systemUptime) === screen.clickShield
        && screen.shield(screen.buttons["edit-active"], clickCount: 2, at: ProcessInfo.processInfo.systemUptime) === screen.clickShield)
    MotionSystem.Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    wait { ghosts() == 0 }
    // A switch that no click on Empezar/Terminar caused (a shortcut, the notch, the timer ending) arms no shield.
    screen.buttons["finish"]!.performClick(nil); wait { ghosts() == 0 }
    screen.beginSession()
    let unarmed = screen.buttons["pause"]!
    try checks.expect("A start that did not come from a click on Empezar takes no double click",
        !unarmed.isHidden && screen.shield(unarmed, clickCount: 2, at: ProcessInfo.processInfo.systemUptime) === unarmed)
    wait { ghosts() == 0 }

    // Context shown after the finish refresh: the dial continues its glide to the lower place, without a jump.
    let late = NSView(); late.setAccessibilityLabel("Contexto tardío")
    screen.setPreparationContext(late, height: 0, hidden: true)
    screen.buttons["finish"]!.performClick(nil)
    let glide = (screen.dial.layer?.animation(forKey: MotionSystem.Motion.moveKey) as? CAKeyframeAnimation)?.values?.first as? NSValue
    let drawnMid = screen.dial.frame.midY + (glide?.caTransform3DValue.m42 ?? 0)
    screen.setPreparationContext(late, height: 40, hidden: false)
    let continued2 = (screen.dial.layer?.animation(forKey: MotionSystem.Motion.moveKey) as? CAKeyframeAnimation)?.values?.first as? NSValue
    try checks.expect("A context shown after the finish refresh moves the dial on from where it is drawn",
        continued2.map { abs(screen.dial.frame.midY + $0.caTransform3DValue.m42 - drawnMid) < 1 } == true)
    let presetsAt = screen.buttons["25"]?.layer?.animation(forKey: MotionSystem.Motion.revealKey)?.beginTime ?? -1
    let lateAt = late.layer?.animation(forKey: MotionSystem.Motion.revealKey)?.beginTime ?? -2
    try checks.expect("A context shown after the finish refresh still enters with the presets row", abs(presetsAt - lateAt) < 0.02)
    wait { ghosts() == 0 && !entering(["start", "25"]) }

    // Temporal evidence without showing any window: the real layer tree rendered offscreen (CARenderer) at fixed
    // moments after Start and after Finish, laid out as filmstrips for visual review.
    let moments = [0.0, 0.04, 0.08, 0.12, 0.16, 0.20, 0.25, 0.30, 0.40, 0.55, 0.75, 1.0]
    func filmstrip(after click: String, to file: String) throws -> [CGImage] {
        window.displayIfNeeded()
        screen.buttons[click]!.performClick(nil)
        screen.layoutSubtreeIfNeeded(); window.displayIfNeeded(); CATransaction.flush()
        let clicked = CACurrentMediaTime()
        guard let layer = screen.layer else { return [] }
        let width = Int(screen.bounds.width), height = Int(screen.bounds.height)
        var frames: [CGImage] = []
        // The screen's timeline is frozen at each moment and its presentation tree drawn (render(in:) shows opacity,
        // position, scale and contents at that time; it does not apply Core Image filters, so blur is not visible).
        defer { layer.speed = 1; layer.timeOffset = 0; CATransaction.flush() }
        for moment in moments {
            layer.speed = 0; layer.timeOffset = clicked + moment; CATransaction.flush()
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { break }
            context.setFillColor(NSColor.white.cgColor); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            if screen.isFlipped { context.translateBy(x: 0, y: CGFloat(height)); context.scaleBy(x: 1, y: -1) }
            (layer.presentation() ?? layer).render(in: context)
            guard let image = context.makeImage() else { break }
            frames.append(image)
        }
        // 6 × 2 grid, each frame labelled with its time after the click.
        let columns = 6, rows = (frames.count + columns - 1) / columns
        guard let first = frames.first, let context = CGContext(data: nil, width: first.width * columns, height: (first.height + 24) * rows,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return frames }
        context.setFillColor(NSColor.gray.cgColor); context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for (index, frame) in frames.enumerated() {
            let x = (index % columns) * first.width, y = context.height - (index / columns + 1) * (first.height + 24)
            context.draw(frame, in: CGRect(x: x, y: y, width: first.width, height: first.height))
            NSString(string: "\(Int(moments[index] * 1000)) ms").draw(at: NSPoint(x: x + 8, y: y + first.height + 4),
                withAttributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: NSColor.white])
        }
        NSGraphicsContext.restoreGraphicsState()
        if let strip = context.makeImage(), let png = NSBitmapImageRep(cgImage: strip).representation(using: .png, properties: [:]) {
            try png.write(to: root.appendingPathComponent(file))
        }
        return frames
    }
    /// Share of bytes that differ noticeably between two frames.
    func change(_ a: CGImage, _ b: CGImage) -> Double {
        guard let x = a.dataProvider?.data as Data?, let y = b.dataProvider?.data as Data?, x.count == y.count, !x.isEmpty else { return 1 }
        return Double(zip(x, y).filter { abs(Int($0) - Int($1)) > 8 }.count) / Double(x.count)
    }
    let starting = try filmstrip(after: "start", to: "start-filmstrip.png")
    wait { ghosts() == 0 && !entering(["pause", "finish"]) }
    let finishing = try filmstrip(after: "finish", to: "finish-filmstrip.png")
    wait { ghosts() == 0 && !entering(["start", "25"]) }
    try checks.expect("Start and Finish render offscreen as filmstrips that change over time and settle",
        starting.count == moments.count && finishing.count == moments.count
        && change(starting[0], starting[4]) > 0.01 && change(starting[10], starting[11]) < 0.002
        && change(finishing[0], finishing[4]) > 0.01 && change(finishing[10], finishing[11]) < 0.002)
}

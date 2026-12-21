import AppKit
import QuartzCore
import Metal
import CoreImage
@testable import MotionSystem

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
var results: [[String: Any]] = []
var failure: String?
func expect(_ name: String, _ value: Bool) throws {
    results.append(["name": name, "passed": value])
    if !value { throw NSError(domain: name, code: 1) }
}
final class Flipped: NSView { override var isFlipped: Bool { true } }
func settle(_ seconds: Double = 0.02) { CATransaction.flush(); RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

do {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

    // Continuous corners: a capsule (radius = half the height) keeps round ends, not bevels; a card keeps its corner inside.
    let roundCapsule = NSBezierPath(continuousRect: NSRect(x: 0, y: 0, width: 30, height: 18), radius: 9)
    let diagonal = NSPoint(x: 9 - 8.5 * cos(.pi / 4), y: 9 - 8.5 * sin(.pi / 4))
    try expect("A capsule's ends stay round (a point just inside the circle is inside)", roundCapsule.contains(diagonal) && !roundCapsule.bounds.isEmpty)
    let card = NSBezierPath(continuousRect: NSRect(x: 0, y: 0, width: 200, height: 80), radius: 14)
    try expect("A continuous card fills its middle and leaves the very corner out",
        card.contains(NSPoint(x: 100, y: 40)) && !card.contains(NSPoint(x: 0.5, y: 0.5)) && card.bounds.insetBy(dx: -0.01, dy: -0.01).contains(NSRect(x: 0, y: 0, width: 200, height: 80)))
    try expect("A huge radius clamps to a capsule", NSBezierPath(continuousRect: NSRect(x: 0, y: 0, width: 30, height: 18), radius: 40).contains(diagonal))

    // Springs: endpoints, near-critical overshoot and settling stay within the documented character.
    for spring in [MotionSpring.snappy, .smooth, .leading, .trailing] {
        let samples = spring.samples()
        let peak = (0...300).map { spring.value(at: Double($0) / 100) }.max() ?? 0
        try expect("Spring \(spring.response)/\(spring.damping) starts at 0 and ends exactly at 1", samples.first == 0 && samples.last == 1)
        try expect("Spring \(spring.response)/\(spring.damping) overshoot stays below 1 %", peak < 1.01)
        try expect("Spring \(spring.response)/\(spring.damping) settles within 0.25–0.75 s", spring.settlingDuration > 0.25 && spring.settlingDuration < 0.75)
    }
    for spring in [MotionSpring.snappy, .smooth, .leading, .trailing, MotionSpring(response: 0.3, damping: 1)] {
        try expect("Spring \(spring.response)/\(spring.damping) released from rest is its step response",
            (0...60).allSatisfy { abs(spring.displacement(at: Double($0) / 100, from: 50, velocity: 0) - 50 * (1 - spring.value(at: Double($0) / 100))) < 1e-6 })
        try expect("Spring \(spring.response)/\(spring.damping) starts at its given speed",
            abs(spring.speed(at: 0.0005, from: 50, velocity: 400) - 400) < 25)
    }
    try expect("Critically damped spring never overshoots", (0...300).allSatisfy { MotionSpring(response: 0.3, damping: 1).value(at: Double($0) / 100) <= 1 })

    // Editores relajados: the «suave» entry is the one spring allowed past 1 % (about 4 %, chosen by Ángel), and it settles.
    let entryPeak = (0...300).map { EditorTokens.entry.value(at: Double($0) / 100) }.max() ?? 0
    try expect("Editor entry spring overshoots softly (2–8 %) and settles within a second",
        entryPeak > 1.02 && entryPeak < 1.08 && EditorTokens.entry.settlingDuration < 1 && EditorTokens.entry.samples().last == 1)
    try expect("Editor swap spring stays within the 1 % rule", ((0...300).map { EditorTokens.swap.value(at: Double($0) / 100) }.max() ?? 0) < 1.01)
    try expect("Tasks are offered Deep Work, Todoist and Notion; blocks add Google",
        EditorDestination.forTasks == [.deepWork, .todoist, .notion] && EditorDestination.forBlocks.last == .google)
    try expect("Switching a filled block to Notion names what is lost; Google keeps location and Meet",
        EditorDestination.notion.lossNotice([.title, .location, .meet]) == "Notion no guarda ubicación y Google Meet. Se perderá al guardar aquí."
        && EditorDestination.google.lossNotice([.title, .location, .meet, .guests]) == nil)
    try expect("Lossy fields carry a note instead of a loss (Notion's range, Todoist's duration)",
        EditorDestination.notion.support(.start) != .none && EditorDestination.todoist.support(.end) != .none
        && EditorDestination.google.support(.priority) == .none)
    var picked = 0
    let chipMenu = EditorChip.menu([EditorChip.Item("Universidad", detail: "Todoist", on: true, mark: .logo(.systemBlue, "U")) {},
                                    EditorChip.Item("Prioridad 2", key: "2", mark: .flag(priority: 2)) { picked = 2 }])
    (chipMenu.items[1] as? EditorMenuItem)?.fire()
    try expect("A chip's menu rows carry their grey detail, ⌘ key, tick and action",
        chipMenu.items[0].attributedTitle?.string == "Universidad\tTodoist" && chipMenu.items[0].state == .on
        && chipMenu.items[1].keyEquivalent == "2" && chipMenu.items[1].keyEquivalentModifierMask == .command && picked == 2)
    let chip = EditorChip("P2", mark: .flag(priority: 2), label: "Prioridad")
    chip.items = { [] }
    try expect("A menu chip is a labelled pop-up button sized to its text", chip.accessibilityRole() == .popUpButton
        && chip.accessibilityLabel() == "Prioridad" && chip.accessibilityValue() as? String == "P2"
        && chip.intrinsicContentSize.width > 40 && chip.intrinsicContentSize.height == EditorTokens.chipHeight)

    // Two-edge indicator: leading edge arrives first, width never collapses, final frame is exact.
    let a = CGRect(x: 0, y: 2, width: 60, height: 28), b = CGRect(x: 120, y: 2, width: 80, height: 28)
    for (from, to) in [(a, b), (b, a)] {
        let track = Motion.edgeTrack(from: from, to: to)
        let forward = to.midX > from.midX
        let leadAhead = track.dropFirst().dropLast().allSatisfy { frame in
            let lead = forward ? (frame.maxX - from.maxX) / (to.maxX - from.maxX) : (frame.minX - from.minX) / (to.minX - from.minX)
            let trail = forward ? (frame.minX - from.minX) / (to.minX - from.minX) : (frame.maxX - from.maxX) / (to.maxX - from.maxX)
            return lead >= trail - 0.002
        }
        try expect("Indicator \(forward ? "forward" : "backward") leading edge stays ahead", leadAhead)
        try expect("Indicator \(forward ? "forward" : "backward") stretches beyond both widths mid-flight",
            track.map(\.width).max()! > max(from.width, to.width) + 4)
        try expect("Indicator \(forward ? "forward" : "backward") ends at the exact target", track.first == CGRect(x: from.minX, y: to.minY, width: from.width, height: to.height) && track.last == to)
    }

    // Layer geometry in a hidden, flipped hierarchy matches the view coordinates used by reveal/move.
    let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 300, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
    let container = Flipped(frame: NSRect(x: 0, y: 0, width: 300, height: 300)); container.wantsLayer = true
    window.contentView = container
    let view = NSView(frame: NSRect(x: 40, y: 50, width: 100, height: 40)); view.wantsLayer = true
    container.addSubview(view); settle()

    Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in false })
    Motion.reveal(view)
    try expect("Invisible content receives no animation", view.layer?.animationKeys()?.isEmpty != false)

    Motion.policy = MotionPolicy(reduceMotion: { true }, visible: { _ in true })
    Motion.reveal(view)
    let reduced = view.layer?.animation(forKey: Motion.revealKey) as? CABasicAnimation
    try expect("Reduce Motion keeps only a 120 ms opacity change", reduced?.keyPath == "opacity" && reduced?.duration == 0.12 && view.layer?.filters?.isEmpty != false)
    Motion.move(view, from: view.frame.offsetBy(dx: 0, dy: -60))
    try expect("Reduce Motion moves layout without animation", view.layer?.animation(forKey: Motion.moveKey) == nil)

    Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    view.layer?.removeAllAnimations() // a fresh entrance, not a continuation of the Reduce Motion fade
    Motion.reveal(view, blur: 0, rise: 10)
    settle(0)
    let entering = view.layer!.presentation()!.frame, model = view.layer!.frame
    try expect("Model frame equals view frame in flipped hierarchy", model == view.frame)
    try expect("Reveal rises from below in view coordinates", entering.minY > model.minY + 5 && abs(entering.minX - model.minX) < 0.5)
    try expect("Reveal keeps the final model opacity", view.alphaValue == 1 && view.layer!.opacity == 1)

    view.layer?.removeAllAnimations()
    Motion.reveal(view, blur: 6, rise: 0, scale: 0.9, anchor: CGPoint(x: 0.5, y: 1))
    let group = view.layer?.animation(forKey: Motion.revealKey) as? CAAnimationGroup
    try expect("Reveal groups opacity, transform and blur under one replaceable key",
        group?.animations?.compactMap { ($0 as? CAPropertyAnimation)?.keyPath }.sorted() == ["filters.motionBlur.inputRadius", "opacity", "transform"]
        && view.layer?.animationKeys() == [Motion.revealKey])
    settle(0)
    let scaled = view.layer!.presentation()!.frame
    try expect("Scaled reveal is anchored at the bottom edge", abs(scaled.maxY - model.maxY) < 0.5 && scaled.width < model.width - 5)
    // The radius is 0 from half the progress: the filter goes then, while the spring tail still runs.
    let clearAt = MotionSpring.snappy.samples().firstIndex { $0 >= 0.5 }.map { MotionSpring.snappy.settlingDuration * Double($0) / 36 } ?? 1
    RunLoop.current.run(until: Date().addingTimeInterval(clearAt + 0.05))
    try expect("Blur filter is removed as soon as its radius reaches 0, before the entrance ends",
        view.contentFilters.isEmpty && !view.layerUsesCoreImageFilters && view.layer?.animation(forKey: Motion.revealKey) != nil)
    RunLoop.current.run(until: Date().addingTimeInterval(MotionSpring.snappy.settlingDuration))
    try expect("Blur filter is removed after the reveal settles", view.layer?.filters?.isEmpty != false)
    // An unblurred entrance replacing a blurred one not drawn yet leaves no filter behind.
    view.layer?.removeAllAnimations()
    Motion.reveal(view, blur: 4); Motion.reveal(view, blur: 0)
    try expect("An unblurred entrance replacing a blurred one not drawn yet removes its filter", view.contentFilters.isEmpty)
    view.layer?.removeAllAnimations()
    // A view whose drawing advances its own state is never captured for a departure, nor any container of it.
    final class LiveDrawing: NSView, MotionUncapturable {}
    let liveContainer = NSView(frame: NSRect(x: 0, y: 0, width: 20, height: 20)); liveContainer.addSubview(LiveDrawing(frame: .zero))
    try expect("Departures refuse to capture a view that draws its own state, or a container of it",
        !Motion.capturable(LiveDrawing(frame: .zero)) && !Motion.capturable(liveContainer) && Motion.capturable(NSView(frame: .zero)))
    // An entrance committed later than it was added (a busy main thread): its blur is dropped when its own
    // radius reaches 0, timed from its committed start, not from when it was added.
    view.layer?.removeAllAnimations()
    Motion.reveal(view, blur: 4)
    if let entrance = view.layer?.animation(forKey: Motion.revealKey)?.copy() as? CAAnimation, let layer = view.layer {
        entrance.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + 0.4
        layer.add(entrance, forKey: Motion.revealKey)
    }
    RunLoop.current.run(until: Date().addingTimeInterval(clearAt + 0.1))
    let keptWhileBlurred = !view.contentFilters.isEmpty
    RunLoop.current.run(until: Date().addingTimeInterval(0.45))
    try expect("A late-committed entrance keeps its blur until its own radius reaches 0, then drops it",
        keptWhileBlurred && view.contentFilters.isEmpty)
    view.layer?.removeAllAnimations()

    Motion.move(view, from: view.frame.offsetBy(dx: 0, dy: -60))
    settle(0)
    let moving = view.layer!.presentation()!.frame
    try expect("Move starts from the previous frame", abs(moving.minY - (model.minY - 60)) < 3)
    settle(0.05)
    let midway = view.layer!.presentation()!.frame
    Motion.move(view, from: view.frame.offsetBy(dx: 0, dy: 30))
    settle(0)
    let retarget = view.layer!.presentation()!.frame
    try expect("Retargeted move keeps the drawn position continuous", retarget.minY < midway.minY + 34 && view.layer?.animationKeys()?.filter { $0 == Motion.moveKey }.count == 1)
    view.layer?.removeAllAnimations()
    // A retarget mid-flight keeps the drawn speed: the new slide leaves at the old one's velocity, not from rest.
    let firstSlide = CACurrentMediaTime()
    Motion.move(view, from: view.frame.offsetBy(dx: 0, dy: -60)); settle(0.06)
    let retargetAt = CACurrentMediaTime()
    Motion.move(view, from: view.frame.offsetBy(dx: 0, dy: -20))
    let slide = (view.layer?.animation(forKey: Motion.moveKey) as? CAKeyframeAnimation)
    let slideY = slide?.values?.prefix(2).compactMap { ($0 as? NSValue)?.caTransform3DValue.m42 } ?? []
    let step = MotionSpring.smooth.settlingDuration / 36
    let drawnSpeed = MotionSpring.smooth.speed(at: retargetAt - firstSlide, from: -60, velocity: 0)
    let slideSpeed = slideY.count == 2 ? Double(slideY[1] - slideY[0]) / step : 0
    let fromRest = slideY.first.map { (MotionSpring.smooth.displacement(at: step, from: Double($0), velocity: 0) - Double($0)) / step } ?? 0
    // Redirected while it moves (a quick Start → Finish reversal), a slide turns at once instead of holding
    // still for the delay meant for a view at rest.
    Motion.move(view, from: view.frame.offsetBy(dx: 0, dy: 30), delay: 0.04)
    try expect("A redirected slide ignores the start delay and keeps moving",
        view.layer?.animation(forKey: Motion.moveKey)?.beginTime == 0)
    try expect("A retargeted slide keeps the drawn speed",
        drawnSpeed > 100 && abs(slideSpeed - drawnSpeed) < abs(fromRest - drawnSpeed) && abs(slideSpeed - drawnSpeed) < 0.35 * drawnSpeed)
    view.layer?.removeAllAnimations()
    // A layout that leaves the view where it is does not cut a slide still running towards that frame.
    Motion.move(view, from: view.frame.offsetBy(dx: 0, dy: -40)); settle(0.05)
    Motion.move(view, from: view.frame)
    try expect("A slide to the same frame keeps running instead of jumping home", view.layer?.animation(forKey: Motion.moveKey) != nil)
    view.layer?.removeAllAnimations()
    // A view that also changes size (the dial in a full-screen window) scales from its old size about its centre.
    let sized = view.frame
    Motion.move(view, from: NSRect(x: sized.midX - sized.width * 0.45, y: sized.midY - sized.height * 0.45 - 30,
                                   width: sized.width * 0.9, height: sized.height * 0.9))
    let resizing: [CATransform3D] = ((view.layer?.animation(forKey: Motion.moveKey) as? CAKeyframeAnimation)?.values ?? [])
        .compactMap { ($0 as? NSValue)?.caTransform3DValue }
    let unit = CGRect(origin: .zero, size: view.bounds.size)
    let firstRect: CGRect = resizing.first.map { unit.applying(CATransform3DGetAffineTransform($0)) } ?? .zero
    let startsOld: Bool = abs(firstRect.width - sized.width * 0.9) < 0.5 && abs(firstRect.midX - unit.midX) < 0.5
    let startsCentred: Bool = abs(firstRect.midY - (unit.midY - 30)) < 0.5
    let endsNew: Bool = resizing.last.map { CATransform3DIsIdentity($0) } ?? false
    try expect("A slide that changes size starts at the old size, centred on the old centre, and ends at the new one",
        startsOld && startsCentred && endsNew)
    view.layer?.removeAllAnimations()
    // Reversed mid-flight to a frame of another size (a quick Start → Finish in a full-screen window): the drawn growth
    // speed, in points per second, carries over although each slide expresses its scale relative to its own size.
    let small = NSRect(x: sized.midX - sized.width * 0.4, y: sized.midY - sized.height * 0.4, width: sized.width * 0.8, height: sized.height * 0.8)
    Motion.move(view, from: small); settle(0.06)
    let growing = Motion.moves.object(forKey: view.layer!)!
    let growingElapsed = view.layer!.convertTime(CACurrentMediaTime(), from: nil) - view.layer!.animation(forKey: Motion.moveKey)!.beginTime
    let pointsBefore = growing.scaleVelocity(after: growingElapsed).x * sized.width
    view.frame = small
    Motion.move(view, from: sized)
    let reversed = Motion.moves.object(forKey: view.layer!)!
    let pointsAfter = reversed.scaleVelocity(after: 0).x * small.width
    try expect("A size-changing slide reversed mid-flight keeps its drawn growth speed (\(Int(pointsBefore)) → \(Int(pointsAfter)) pt/s)",
        abs(pointsBefore) > 1 && abs(pointsAfter - pointsBefore) < abs(pointsBefore) * 0.1)
    view.layer?.removeAllAnimations(); view.frame = sized
    // Two slides in the same turn (layout settles twice before anything is drawn): the second continues from
    // where the first draws the view, not from the model frame.
    let origin = view.frame
    Motion.move(view, from: origin.offsetBy(dx: 0, dy: -40))
    var shifted = view.frame; shifted.origin.y += 40; view.frame = shifted
    Motion.move(view, from: origin)
    let chained = (view.layer?.animation(forKey: Motion.moveKey) as? CAKeyframeAnimation)?.values?.first as? NSValue
    try expect("A second slide in the same turn starts where the first one draws the view",
        chained.map { abs($0.caTransform3DValue.m42 - (-80)) < 1 } == true)
    view.layer?.removeAllAnimations(); view.frame = origin
    // A slide over a view still rising in its entrance takes over the drawn rise instead of snapping it away.
    Motion.reveal(view, blur: 0, rise: 6); settle(0.04)
    let rising = view.layer?.presentation()?.transform.m42 ?? 0
    Motion.move(view, from: origin.offsetBy(dx: 0, dy: 20))
    let absorbed = (view.layer?.animation(forKey: Motion.moveKey) as? CAKeyframeAnimation)?.values?.first as? NSValue
    try expect("A slide over a rising entrance starts from the drawn rise",
        abs(rising) > 0.5 && absorbed.map { abs($0.caTransform3DValue.m42 - (20 + rising)) < 0.5 } == true)
    // The slide owns the transform from then on: the entrance keeps its fade on its own start, without its rise.
    func animatesTransform(_ animation: CAAnimation?) -> Bool {
        ((animation as? CAAnimationGroup)?.animations ?? []).contains { ($0 as? CAPropertyAnimation)?.keyPath == "transform" }
    }
    let handedOver = view.layer?.animation(forKey: Motion.revealKey)
    try expect("A slide taking over an entrance removes the entrance's rise and keeps its fade on the same timeline",
        handedOver != nil && !animatesTransform(handedOver) && handedOver!.beginTime > 0
        && ((handedOver as? CAAnimationGroup)?.animations ?? []).contains { ($0 as? CAPropertyAnimation)?.keyPath == "opacity" })
    view.layer?.removeAllAnimations()
    // Revealing a view while it slides: the entrance fades in place and the slide keeps carrying it.
    view.frame = origin
    Motion.move(view, from: origin.offsetBy(dx: 0, dy: 30)); settle(0.04)
    Motion.reveal(view, blur: 0, rise: 6)
    try expect("An entrance over a running slide does not replace the slide's transform",
        view.layer?.animation(forKey: Motion.moveKey) != nil && view.layer?.animation(forKey: Motion.revealKey) != nil
        && !animatesTransform(view.layer?.animation(forKey: Motion.revealKey)))
    view.layer?.removeAllAnimations()
    // An entrance that a slide took over, revealed again: its continuation fades without touching the slide.
    view.frame = origin
    Motion.reveal(view, blur: 0, rise: 6); settle(0.04)
    Motion.move(view, from: origin.offsetBy(dx: 0, dy: 20)); settle(0.04)
    Motion.reveal(view, blur: 0, rise: 6)
    let continued = view.layer?.animation(forKey: Motion.fadeKey)
    try expect("A continuation over a running slide leaves the slide's transform alone",
        continued != nil && view.layer?.animation(forKey: Motion.moveKey) != nil && !animatesTransform(continued))
    view.layer?.removeAllAnimations()
    // An entrance not drawn yet (this same turn, or waiting for its row): the view was never seen at its previous
    // frame, so no slide is added and the entrance rises in place at the new frame, as its row does.
    view.frame = origin
    Motion.reveal(view, blur: 0, rise: 6)
    Motion.move(view, from: origin.offsetBy(dx: 0, dy: 20))
    let sameTurnSlide = view.layer?.animation(forKey: Motion.moveKey)
    view.layer?.removeAllAnimations()
    Motion.reveal(view, delay: 0.3, blur: 0, rise: 6); settle(0.04)
    Motion.move(view, from: origin.offsetBy(dx: 0, dy: 20))
    let waitingSlide = view.layer?.animation(forKey: Motion.moveKey)
    try expect("A view whose entrance is not drawn yet is not slid from a frame where it was never seen",
        sameTurnSlide == nil && waitingSlide == nil && view.layer?.animation(forKey: Motion.revealKey) != nil)
    view.layer?.removeAllAnimations(); view.frame = origin
    // Revealing again mid-entrance continues from the drawn opacity instead of restarting from transparent.
    Motion.reveal(view, rise: 6); settle(0.08)
    let shownOpacity = view.layer?.presentation()?.opacity ?? 0
    Motion.reveal(view, rise: 6)
    let handover = (view.layer?.animation(forKey: Motion.fadeKey) as? CAAnimationGroup)?.animations?
        .compactMap { $0 as? CABasicAnimation }.first { $0.keyPath == "opacity" }
    try expect("A second reveal mid-entrance continues from what is drawn",
        shownOpacity > 0.2 && view.layer?.animation(forKey: Motion.revealKey) == nil
        && ((handover?.fromValue as? NSNumber)?.floatValue).map { abs($0 - shownOpacity) < 0.05 } == true)
    Motion.settle(view); view.layer?.removeAllAnimations()
    // A second entrance for a later row (a quick Finish → Start → Finish) still waits for its row's turn.
    Motion.reveal(view, rise: 6); settle(0.08)
    Motion.reveal(view, delay: 0.2, rise: 6)
    let waiting = view.layer?.animation(forKey: Motion.fadeKey)
    try expect("A second entrance keeps its row's delay, holding what is drawn until then",
        waiting.map { $0.beginTime > 0 && $0.fillMode == .backwards } == true)
    // A third entrance while that continuation holds for its row continues it too, never restarting from transparent.
    settle(0.02)
    let holding = view.layer?.presentation()?.opacity ?? 0
    Motion.reveal(view, delay: 0.2, rise: 6)
    let third = (view.layer?.animation(forKey: Motion.fadeKey) as? CAAnimationGroup)?.animations?
        .compactMap { $0 as? CABasicAnimation }.first { $0.keyPath == "opacity" }
    try expect("A third entrance continues the held continuation from what is drawn (\(holding))",
        holding > 0.2 && view.layer?.animation(forKey: Motion.revealKey) == nil
        && ((third?.fromValue as? NSNumber)?.floatValue).map { abs($0 - holding) < 0.05 } == true)
    Motion.settle(view); view.layer?.removeAllAnimations()
    // A view entering to a partial opacity, continued: the continuation glides the rise home, it does not hold it.
    view.alphaValue = 0.5
    Motion.reveal(view, rise: 6); settle(0.08)
    Motion.reveal(view, rise: 6)
    let partial = (view.layer?.animation(forKey: Motion.fadeKey) as? CAAnimationGroup)?.animations?
        .compactMap { $0 as? CABasicAnimation }.first { $0.keyPath == "transform" }
    try expect("Continuing an entrance to a partial opacity glides its rise home",
        (partial?.toValue as? NSValue).map { CATransform3DIsIdentity($0.caTransform3DValue) } == true)
    Motion.settle(view); view.layer?.removeAllAnimations(); view.alphaValue = 1
    // Second and third entrances in the same turn, without delay: the third continues the second, not from transparent.
    Motion.reveal(view, rise: 6); settle(0.08)
    let halfShown = view.layer?.presentation()?.opacity ?? 0
    Motion.reveal(view, rise: 6); Motion.reveal(view, rise: 6)
    let thirdSameTurn = (view.layer?.animation(forKey: Motion.fadeKey) as? CAAnimationGroup)?.animations?
        .compactMap { $0 as? CABasicAnimation }.first { $0.keyPath == "opacity" }
    try expect("A third entrance in the same turn continues from what is drawn (\(halfShown))",
        halfShown > 0.2 && view.layer?.animation(forKey: Motion.revealKey) == nil
        && ((thirdSameTurn?.fromValue as? NSNumber)?.floatValue).map { abs($0 - halfShown) < 0.05 } == true)
    Motion.settle(view)
    view.layer?.removeAllAnimations(); view.frame = origin
    // A fresh entrance takes over a fade still running, so the fade cannot later clear the entrance's blur.
    Motion.fade(view, to: 1, duration: 0.3)
    view.layer?.removeAnimation(forKey: Motion.revealKey)
    Motion.reveal(view, blur: 4)
    try expect("A fresh entrance replaces a running fade", view.layer?.animation(forKey: Motion.fadeKey) == nil
        && view.layer?.animation(forKey: Motion.revealKey) != nil)
    Motion.settle(view)
    // Closing before an entrance is drawn (same turn, or still waiting for its delay) fades from unseen, never from full.
    func fadeStart() -> Float? {
        ((view.layer?.animation(forKey: Motion.fadeKey) as? CAAnimationGroup)?.animations?
            .compactMap { $0 as? CABasicAnimation }.first { $0.keyPath == "opacity" }?.fromValue as? NSNumber)?.floatValue
    }
    Motion.reveal(view, blur: 5, rise: 6); Motion.fade(view, to: 0, duration: 0.2)
    let sameTurn = fadeStart()
    Motion.settle(view); view.alphaValue = 1
    Motion.reveal(view, delay: 0.3, blur: 5, rise: 6); settle(0.03); Motion.fade(view, to: 0, duration: 0.2)
    let delayed = fadeStart()
    try expect("Closing before an entrance is drawn starts from unseen, without a flash",
        sameTurn == 0 && delayed == 0 && view.contentFilters.isEmpty)
    Motion.settle(view); view.alphaValue = 1
    // A blurred fade removed before it finishes still clears its blur when nothing else owns it.
    Motion.reveal(view, blur: 5, rise: 6); settle(0.06)
    Motion.fade(view, to: 0, duration: 0.4)
    let blurredFade = !view.contentFilters.isEmpty
    view.layer?.removeAnimation(forKey: Motion.fadeKey); settle(0.03)
    try expect("A blurred fade removed early clears its blur", blurredFade && view.contentFilters.isEmpty)
    Motion.settle(view); view.alphaValue = 1

    // A fade to a partial opacity below the drawn one, over a view still rising, glides the offset home rather than
    // holding it and jumping at the end; only a fade to nothing holds it.
    Motion.reveal(view, blur: 0, rise: 6); settle(0.06)
    Motion.fade(view, to: 0.05, duration: 0.2)
    let partialShape = (view.layer?.animation(forKey: Motion.fadeKey) as? CAAnimationGroup)?.animations?
        .compactMap { $0 as? CABasicAnimation }.first { $0.keyPath == "transform" }
    try expect("A fade to a partial opacity glides a drawn offset home instead of jumping at its end",
        (partialShape?.toValue as? NSValue).map { CATransform3DIsIdentity($0.caTransform3DValue) } == true)
    Motion.settle(view); view.alphaValue = 1

    let highlight = CALayer(); highlight.frame = a; container.layer?.addSublayer(highlight)
    highlight.frame = b
    Motion.stretch(highlight, from: a, to: b, key: "selection")
    let stretch = highlight.animation(forKey: "selection") as? CAAnimationGroup
    try expect("Stretch animates position.x and width only", stretch?.animations?.compactMap { ($0 as? CAPropertyAnimation)?.keyPath }.sorted() == ["bounds.size.width", "position.x"])

    let leaving = NSTextField(labelWithString: "Empezar"); leaving.frame = NSRect(x: 10, y: 200, width: 120, height: 20)
    container.addSubview(leaving); settle()
    Motion.dissolve([leaving], in: container); leaving.isHidden = true
    let ghosts = container.subviews.filter { $0.identifier?.rawValue == "motion-ghost" }
    try expect("Dissolve leaves one inaccessible image while the real control hides at once",
        ghosts.count == 1 && ghosts[0].frame == leaving.frame && !ghosts[0].isAccessibilityElement() && leaving.isHidden)
    RunLoop.current.run(until: Date().addingTimeInterval(0.3))
    try expect("Dissolve image removes itself", container.subviews.allSatisfy { $0.identifier?.rawValue != "motion-ghost" })
    // Reversed while its image is still leaving: the control takes over from the image's drawn opacity at once.
    leaving.isHidden = false; leaving.layer?.removeAllAnimations()
    Motion.dissolve([leaving], in: container); leaving.isHidden = true
    RunLoop.current.run(until: Date().addingTimeInterval(0.03))
    let leftImage = container.subviews.last { $0.identifier?.rawValue == "motion-ghost" } as? MotionGhost
    let imageState = leftImage.map(Motion.drawnState)
    leaving.isHidden = false
    Motion.reveal(leaving, delay: 0.3, blur: 5, rise: 6)
    let takeoverParts = (leaving.layer?.animation(forKey: Motion.fadeKey) as? CAAnimationGroup)?.animations?.compactMap { $0 as? CABasicAnimation } ?? []
    let takeover = takeoverParts.first { $0.keyPath == "opacity" }
    let takeoverBlur = (takeoverParts.first { $0.keyPath == "filters.\(Motion.blurFilterName).inputRadius" }?.fromValue as? NSNumber)?.doubleValue
    try expect("A control coming back while its image leaves takes over from the image's drawn opacity, sharp with no live blur (\(imageState.map { "\($0.opacity), \($0.blur)" } ?? "-"))",
        (imageState?.opacity ?? 0) > 0.05 && (imageState?.opacity ?? 1) < 1 && leftImage?.superview == nil
        && (takeover?.fromValue as? NSNumber)?.floatValue == imageState?.opacity && takeover?.beginTime == 0
        && takeoverBlur == nil && !leaving.contentFilters.contains { $0.name == Motion.blurFilterName }
        && leaving.layer?.animation(forKey: Motion.revealKey) == nil)
    // An image holding an offset (a control that was still rising when it left) hands that offset over too.
    Motion.settle(leaving); leaving.isHidden = false
    Motion.reveal(leaving, blur: 0, rise: 6); settle(0.03)
    Motion.dissolve([leaving], in: container); leaving.isHidden = true
    let risingImage = container.subviews.last { $0.identifier?.rawValue == "motion-ghost" } as? MotionGhost
    let heldOffset = risingImage.map(Motion.drawnState)?.transform.m42 ?? 0
    leaving.isHidden = false
    Motion.reveal(leaving, blur: 0, rise: 6)
    let carried = ((leaving.layer?.animation(forKey: Motion.fadeKey) as? CAAnimationGroup)?.animations?
        .compactMap { $0 as? CABasicAnimation }.first { $0.keyPath == "transform" }?.fromValue as? NSValue)?.caTransform3DValue.m42
    try expect("A control coming back while its image leaves takes over the image's drawn offset (\(heldOffset))",
        abs(heldOffset) > 0.1 && carried.map { abs($0 - heldOffset) < 0.001 } == true)
    Motion.settle(leaving)
    leaving.isHidden = false
    Motion.reveal(leaving, delay: 0.5); settle(0)
    Motion.dissolve([leaving], in: container)
    try expect("Dissolve starts from the drawn opacity: an unseen control leaves no ghost",
        container.subviews.allSatisfy { $0.identifier?.rawValue != "motion-ghost" })
    // Reversed before the first frame: an entrance added this same turn has shown nothing, so nothing leaves.
    leaving.layer?.removeAllAnimations()
    Motion.reveal(leaving, delay: 0.2)
    Motion.dissolve([leaving], in: container)
    try expect("An entrance reversed before its first frame leaves no ghost",
        container.subviews.allSatisfy { $0.identifier?.rawValue != "motion-ghost" })
    leaving.layer?.removeAllAnimations()
    // Leaving mid-entrance keeps the drawn blur: the ghost does not snap sharp on its first frame.
    Motion.reveal(leaving, blur: 5); settle(0.05)
    let enteringBlur = (leaving.layer?.presentation()?.value(forKeyPath: "filters.\(Motion.blurFilterName).inputRadius") as? NSNumber)?.doubleValue ?? 0
    Motion.dissolve([leaving], in: container)
    let blurredGhost = container.subviews.last { $0.identifier?.rawValue == "motion-ghost" }
    let blurredPart = blurredGhost?.layer?.sublayers?.first { $0.animation(forKey: "motion-dissolve-blur") != nil }
    let ghostBlur = ((blurredPart?.animation(forKey: "motion-dissolve-blur") as? CABasicAnimation)?.fromValue as? NSNumber)?.doubleValue
    try expect("A control dissolving mid-entrance leaves from its drawn blur",
        enteringBlur > 0.1 && ghostBlur.map { abs($0 - min(enteringBlur, 5) / 5) < 0.01 } == true)
    // The leaving image is static: its blur is precomputed, so no live Core Image filter runs on any ghost.
    try expect("A dissolve runs no Core Image filter: it cross-fades a sharp and a precomputed soft image",
        blurredGhost?.contentFilters.isEmpty == true && blurredGhost?.layerUsesCoreImageFilters == false
            && blurredGhost?.layer?.sublayers?.count == 2 && blurredGhost?.layer?.sublayers?.allSatisfy { $0.filters == nil } == true)
    if let sample = NSImage(size: NSSize(width: 60, height: 20), flipped: false, drawingHandler: { rect in
        NSColor.white.setFill(); NSBezierPath(rect: rect.insetBy(dx: 20, dy: 6)).fill(); return true })
        .cgImage(forProposedRect: nil, context: nil, hints: nil), let soft = Motion.blurredCopy(sample, radius: Motion.dissolveBlur * CGFloat(sample.width) / 60),
       let data = soft.dataProvider?.data as Data? {
        // Alpha just outside the sharp square: zero in the source, partly covered once softened.
        let row = soft.height / 2, column = 19 * soft.width / 60
        let alpha = data[row * soft.bytesPerRow + column * 4 + 3]
        try expect("The precomputed dissolve image is soft and keeps its size (edge alpha \(alpha))",
            soft.width == sample.width && soft.height == sample.height && alpha > 10 && alpha < 245)
    } else { try expect("The precomputed dissolve image is soft and keeps its size", false) }
    // A control that fills its bounds (a black capsule): the soft copy spreads past its silhouette instead of
    // cutting the blur at the edge, and the ghost's soft layer covers that margin.
    if let full = NSImage(size: NSSize(width: 60, height: 20), flipped: false, drawingHandler: { rect in
        NSColor.black.setFill(); rect.fill(); return true }).cgImage(forProposedRect: nil, context: nil, hints: nil),
       let soft = Motion.blurredCopy(full, radius: 10, bleed: 20), let data = soft.dataProvider?.data as Data? {
        // Radius and bleed as a Retina dissolve uses them (5 pt blur, twice that margin); 3 px outside the edge.
        let row = soft.height / 2, outside = 20 - 3
        let alpha = data[row * soft.bytesPerRow + outside * 4 + 3]
        let ghostSoft = blurredPart?.frame, ghostBounds = blurredGhost?.bounds
        try expect("A dissolving image bleeds its blur past the control's edges (alpha \(alpha) outside)",
            soft.width == full.width + 40 && soft.height == full.height + 40 && alpha > 10
            && ghostSoft.flatMap { soft in ghostBounds.map { soft.contains($0) && soft.width > $0.width } } == true)
    } else { try expect("A dissolving image bleeds its blur past the control's edges", false) }
    Motion.settle(container)
    // Nested below the container (a control in a scrolled body), a control still rising leaves from its drawn offset.
    let body = NSView(frame: NSRect(x: 20, y: 20, width: 300, height: 200)); body.wantsLayer = true; container.addSubview(body)
    let nested = NSTextField(labelWithString: "Pausar"); nested.frame = NSRect(x: 10, y: 50, width: 120, height: 20)
    body.addSubview(nested)
    let above = NSView(frame: NSRect(x: 0, y: 0, width: 80, height: 80)); container.addSubview(above); settle()
    Motion.reveal(nested, rise: 6); settle(0.03)
    let nestedRise = nested.layer?.presentation()?.transform.m42 ?? 0
    Motion.dissolve([nested], in: container)
    let nestedGhost = container.subviews.last { $0.identifier?.rawValue == "motion-ghost" }
    // The offset is expressed in the container: same direction on screen whatever each view's flippedness.
    let expectedRise = container.convert(NSPoint(x: 0, y: nestedRise), from: body).y - container.convert(NSPoint.zero, from: body).y
    try expect("A nested control dissolving mid-entrance leaves from its drawn offset (rise \(nestedRise), ghost \(nestedGhost?.layer?.transform.m42 ?? -99), ghost exists \(nestedGhost != nil))",
        abs(nestedRise) > 0.5 && nestedGhost.map { abs(($0.layer?.transform.m42 ?? 0) - expectedRise) < 0.01 } == true)
    let order = container.subviews
    try expect("A nested control's leaving image stacks just above its body, under the body's later siblings",
        nestedGhost.flatMap { ghost in order.firstIndex { $0 === ghost } } == order.firstIndex { $0 === body }.map { $0 + 1 }
        && (order.firstIndex { $0 === above } ?? 0) > (nestedGhost.flatMap { ghost in order.firstIndex { $0 === ghost } } ?? Int.max))
    // Coming back while that image leaves, the nested control takes over its offset, converted into its own body.
    let nestedHeld = (nestedGhost as? MotionGhost).map(Motion.drawnState)?.transform.m42 ?? 0
    Motion.reveal(nested, rise: 6)
    let nestedCarried = ((nested.layer?.animation(forKey: Motion.fadeKey) as? CAAnimationGroup)?.animations?
        .compactMap { $0 as? CABasicAnimation }.first { $0.keyPath == "transform" }?.fromValue as? NSValue)?.caTransform3DValue.m42
    let nestedExpected = body.convert(NSPoint(x: 0, y: nestedHeld), from: container).y - body.convert(NSPoint.zero, from: container).y
    try expect("A nested control coming back while its image leaves takes over the image's offset in its own body (\(nestedHeld) → \(nestedCarried ?? -99))",
        abs(nestedHeld) > 0.5 && nestedCarried.map { abs($0 - nestedExpected) < 0.01 && abs($0 - nestedRise) < 0.01 } == true)
    Motion.settle(container); body.removeFromSuperview(); above.removeFromSuperview()
    var stopped = 0, frames = 0
    let clock = MotionClock()
    clock.start(for: leaving, frame: { _ in frames += 1; return true }, stop: { stopped += 1 })
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in false })
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    try expect("Motion clock ticks while visible and stops once when the view can no longer animate", frames > 0 && stopped == 1 && !clock.running)
    Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    weak var released: MotionClock?
    do {
        let temporary = MotionClock(); released = temporary
        temporary.start(for: leaving, frame: { _ in true }, stop: {})
    }
    try expect("A released motion clock invalidates its timer", released == nil)

    // Settling: hiding a screen or turning on Reduce Motion ends everything at the model state.
    let screen = Flipped(frame: NSRect(x: 0, y: 0, width: 300, height: 300)); container.addSubview(screen)
    let row = NSView(frame: NSRect(x: 10, y: 10, width: 80, height: 20)); screen.addSubview(row)
    Motion.reveal(row, delay: 0.3, blur: 4)
    Motion.dissolve([leaving], in: screen)
    Motion.settle(screen)
    try expect("Settling a hidden screen removes entrances, blur and departing images",
        row.layer?.animation(forKey: Motion.revealKey) == nil && row.contentFilters.isEmpty
        && screen.subviews.allSatisfy { $0.identifier?.rawValue != "motion-ghost" })
    Motion.reveal(row, blur: 4)
    Motion.policy = MotionPolicy(reduceMotion: { true }, visible: { _ in true })
    Motion.reveal(row, blur: 4)
    try expect("A Reduce Motion entrance replacing a blurred one clears the blur", row.contentFilters.isEmpty)

    // Notifications settle without anyone calling settle: Reduce Motion turning on, and a window leaving the screen.
    Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    let capsule = CALayer(); capsule.frame = a; container.layer?.addSublayer(capsule)
    Motion.stretch(capsule, from: a, to: b, key: "selection")
    Motion.policy = MotionPolicy(reduceMotion: { true }, visible: { _ in true })
    NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    settle(0.02)
    try expect("Turning on Reduce Motion settles a stretching capsule", capsule.animation(forKey: "selection") == nil)
    Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    Motion.reveal(row, delay: 0.3)
    NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
    settle(0.02)
    try expect("A window that is no longer visible settles the entrances inside it", row.layer?.animation(forKey: Motion.revealKey) == nil)
    let custom = CIFilter(name: "CIColorInvert")!; custom.name = "custom"
    row.contentFilters = [custom]
    Motion.reveal(row, blur: 4); Motion.settle(row)
    try expect("Settling removes only the motion blur", row.contentFilters.map(\.name) == ["custom"])
    row.contentFilters = []

    // A view clipped by a scroll view leaves only its visible part.
    Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 100, width: 200, height: 50))
    let document = Flipped(frame: NSRect(x: 0, y: 0, width: 200, height: 400)); scroll.documentView = document
    let tall = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 400)); tall.wantsLayer = true; document.addSubview(tall)
    container.addSubview(scroll); settle()
    Motion.dissolve([tall], in: container)
    let clipped = container.subviews.first { $0.identifier?.rawValue == "motion-ghost" }
    try expect("Dissolve of scrolled content stays inside its visible area", clipped.map { $0.frame.height <= 50.5 } == true)
    Motion.settle(container)

    // Successive departures stagger; a half-transparent control leaves from its own opacity, counted once.
    let first = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 20)), second = NSView(frame: NSRect(x: 50, y: 0, width: 40, height: 20))
    for item in [first, second] { item.wantsLayer = true; container.addSubview(item) }
    second.alphaValue = 0.5; settle()
    Motion.dissolve(rows: [[first], [second]], in: container, stagger: Motion.Stagger.leaving)
    let staggered = container.subviews.filter { $0.identifier?.rawValue == "motion-ghost" }
    let groups = staggered.compactMap { $0.layer?.animation(forKey: "motion-dissolve") as? CABasicAnimation }
    let secondFade = groups.last?.fromValue as? Float
    try expect("Dissolve staggers successive images and holds them until their turn",
        groups.count == 2 && groups[0].beginTime == 0 && groups[1].beginTime > 0 && groups[1].fillMode == CAMediaTimingFillMode.backwards)
    try expect("Dissolve starts from the drawn opacity without counting the view alpha twice", secondFade.map { abs($0 - 0.5) < 0.01 } == true)
    Motion.settle(container); first.removeFromSuperview(); second.removeFromSuperview()

    // A capsule under its label: their images keep that order, so the capsule never covers the departing label.
    let pill = NSView(frame: NSRect(x: 0, y: 40, width: 80, height: 24)), label = NSView(frame: NSRect(x: 4, y: 44, width: 72, height: 16))
    for item in [pill, label] { item.wantsLayer = true; container.addSubview(item) }
    let top = NSView(frame: NSRect(x: 200, y: 200, width: 20, height: 20)); top.wantsLayer = true; container.addSubview(top)
    settle()
    Motion.dissolve(rows: [[label, pill]], in: container)
    let images = container.subviews.filter { $0.identifier?.rawValue == "motion-ghost" }
    let index = { (frame: NSRect) in container.subviews.firstIndex { $0.identifier?.rawValue == "motion-ghost" && $0.frame == frame } ?? -1 }
    try expect("Departing images keep the stacking order of the views they replace",
        images.count == 2 && index(pill.frame) < index(label.frame) && index(label.frame) < container.subviews.firstIndex(of: top)!)
    Motion.settle(container); for item in [pill, label, top] { item.removeFromSuperview() }

    // A control inside a hidden container leaves nothing; inside a half-transparent one it leaves at that opacity.
    let holder = NSView(frame: NSRect(x: 0, y: 100, width: 100, height: 40)); holder.wantsLayer = true; container.addSubview(holder)
    let inner = NSView(frame: NSRect(x: 0, y: 0, width: 60, height: 20)); inner.wantsLayer = true; holder.addSubview(inner)
    holder.isHidden = true; settle()
    Motion.dissolve([inner], in: container)
    let hiddenGhosts = container.subviews.filter { $0.identifier?.rawValue == "motion-ghost" }.count
    holder.isHidden = false; holder.alphaValue = 0.5; settle()
    Motion.dissolve([inner], in: container)
    let faint = container.subviews.first { $0.identifier?.rawValue == "motion-ghost" }
    let faintFrom = (faint?.layer?.animation(forKey: "motion-dissolve") as? CABasicAnimation)?.fromValue as? Float
    try expect("Dissolve never shows a control the user could not see, nor brighter than it was",
        hiddenGhosts == 0 && faintFrom.map { abs($0 - 0.5) < 0.01 } == true)
    Motion.settle(container); holder.removeFromSuperview()
    // A capsule still stretching leaves from its drawn position and width, not from its final frame.
    let stretched = NSView(frame: NSRect(x: 10, y: 300, width: 60, height: 24)); stretched.wantsLayer = true
    stretched.layer?.backgroundColor = NSColor.white.cgColor; container.addSubview(stretched); settle()
    Motion.stretchIndicator(stretched, to: NSRect(x: 200, y: 300, width: 90, height: 24), animated: true)
    var stretching: CALayer?
    for _ in 0..<20 where stretching.map({ abs($0.position.x - stretched.layer!.position.x) > 20 }) != true {
        settle(0.005); stretching = stretched.layer?.presentation()
    }
    Motion.dissolve([stretched], in: container)
    let stretchedGhost = container.subviews.last { $0.identifier?.rawValue == "motion-ghost" }
    let drawnMinX = stretching.map { $0.position.x - stretched.layer!.anchorPoint.x * $0.bounds.width } ?? -1
    try expect("A capsule dissolving mid-stretch leaves from where it is drawn",
        stretchedGhost.map { abs($0.frame.minX - drawnMinX) < 8 && abs($0.frame.minX - stretched.frame.minX) > 20 } == true)
    try expect("A stretched capsule's departing image keeps its rounded ends",
        stretchedGhost?.layer?.sublayers?.count == 2
            && stretchedGhost?.layer?.sublayers?.allSatisfy { $0.contentsCenter.minX > 0.05 && $0.contents != nil } == true)
    Motion.settle(container); stretched.removeFromSuperview()
    // A quick reversal keeps the capsule's drawn speed: its edges ease out of their motion before turning back.
    let reversing = NSView(frame: NSRect(x: 10, y: 340, width: 60, height: 24)); reversing.wantsLayer = true; container.addSubview(reversing); settle()
    Motion.stretchIndicator(reversing, to: NSRect(x: 200, y: 340, width: 90, height: 24), animated: true); settle(0.06)
    let drawnBeforeTurn = reversing.layer?.presentation()?.position.x ?? -1
    Motion.stretchIndicator(reversing, to: NSRect(x: 10, y: 340, width: 60, height: 24), animated: true)
    let back = (reversing.layer?.animation(forKey: "selection") as? CAAnimationGroup)?.animations?
        .compactMap { $0 as? CAKeyframeAnimation }.first { $0.keyPath == "position.x" }?.values?.compactMap { ($0 as? NSNumber)?.doubleValue } ?? []
    try expect("A reversed capsule carries its drawn speed into the turn and still ends on the target",
        back.count > 2 && back[1] > back[0] && back.last == 10 && back[0] > 10 && abs(back[0] - Double(drawnBeforeTurn)) < 1)
    Motion.settle(container); reversing.removeFromSuperview()
    // Core Image compositing someone else turned on stays on when the entrance blur is removed.
    let foreign = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 20)); foreign.wantsLayer = true
    foreign.layerUsesCoreImageFilters = true; container.addSubview(foreign)
    Motion.reveal(foreign, blur: 4); Motion.removeBlur(foreign)
    try expect("Removing the entrance blur keeps Core Image compositing enabled by someone else", foreign.layerUsesCoreImageFilters)
    Motion.settle(container); foreign.removeFromSuperview()

    // Settling a screen also ends CPU-drawn motion inside it, drawing its final frame once.
    let drawn = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10)); container.addSubview(drawn)
    let cpuClock = MotionClock(); var finals = 0
    cpuClock.start(for: drawn, frame: { _ in true }, stop: { finals += 1 })
    let outside = NSView(frame: .zero), otherClock = MotionClock()
    otherClock.start(for: outside, frame: { _ in true }, stop: {})
    Motion.settle(container)
    try expect("Settling a screen finishes its motion clocks and leaves others running", finals == 1 && !cpuClock.running && otherClock.running)
    otherClock.cancel(); drawn.removeFromSuperview()

    // The default policy treats a window that is not on screen as invisible.
    let savedPolicy = Motion.policy; Motion.policy = MotionPolicy()
    try expect("The default policy never animates in a window that is not visible", !Motion.policy.visible(container))
    Motion.policy = savedPolicy

    Motion.policy = MotionPolicy(reduceMotion: { true }, visible: { _ in true })
    Motion.dissolve([leaving], in: container)
    try expect("Reduce Motion dissolves nothing", container.subviews.allSatisfy { $0.identifier?.rawValue != "motion-ghost" })
    // GPU cost of the motion blur, rendered offscreen (no window) at 2x: 15 blurred controls is the most the
    // Start/Finish choreography blurs at once (counted in swift-session-features); the whole-tab entry blurs one layer.
    if let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() {
        let size = CGSize(width: 560, height: 660), scale: CGFloat = 2
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(size.width * scale), height: Int(size.height * scale), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]; descriptor.storageMode = .private
        func frameMs(blurredControls: Int, wholeTab: Bool) -> Double {
            let root = CALayer(), content = CALayer()
            root.anchorPoint = .zero; root.bounds = CGRect(origin: .zero, size: size); root.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
            root.backgroundColor = NSColor.black.cgColor; content.frame = root.bounds; root.addSublayer(content)
            func blur(_ radius: Double) -> [CIFilter] {
                guard let filter = CIFilter(name: "CIGaussianBlur") else { return [] }
                filter.setValue(radius, forKey: kCIInputRadiusKey); filter.name = Motion.blurName; return [filter]
            }
            for index in 0..<30 {
                let control = CALayer(); control.cornerRadius = 22; control.backgroundColor = NSColor(white: 0.25, alpha: 1).cgColor
                control.frame = CGRect(x: 40 + CGFloat(index % 4) * 120, y: 40 + CGFloat(index / 4) * 75, width: 110, height: 44)
                if index < blurredControls { control.filters = blur(5) }
                content.addSublayer(control)
            }
            if wholeTab { content.filters = blur(4) }
            guard let texture = device.makeTexture(descriptor: descriptor) else { return .infinity }
            let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue])
            renderer.layer = root; renderer.bounds = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
            var samples: [Double] = []
            for frame in 0..<70 {
                CATransaction.begin(); CATransaction.setDisableActions(true)
                content.sublayers?.forEach { $0.opacity = Float(0.6 + 0.4 * sin(Double(frame) / 4)) }
                CATransaction.commit(); CATransaction.flush()
                let began = CACurrentMediaTime()
                renderer.beginFrame(atTime: began, timeStamp: nil); renderer.addUpdate(renderer.bounds); renderer.render(); renderer.endFrame()
                let fence = queue.makeCommandBuffer(); fence?.commit(); fence?.waitUntilCompleted()
                samples.append((CACurrentMediaTime() - began) * 1000)
            }
            let sorted = samples.dropFirst(10).sorted()
            return sorted[sorted.count / 2]
        }
        let plain = frameMs(blurredControls: 0, wholeTab: false)
        let controls = frameMs(blurredControls: 15, wholeTab: false)
        let tab = frameMs(blurredControls: 0, wholeTab: true)
        try? JSONSerialization.data(withJSONObject: ["gpu": device.name, "noBlurMedianMs": plain, "fifteenBlurredControlsMedianMs": controls,
            "wholeTabBlurMedianMs": tab], options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent("blur-gpu.json"))
        try expect("The busiest choreography blur renders within a 60 Hz frame on the GPU", controls < 16.7 && tab < 16.7)
    }

    // Theme change (TemaTransicion): a native Core Animation crossfade of the content (200 ms, Reduce Motion 150 ms);
    // hidden windows change at once.
    do {
        let savedPolicy = Motion.policy
        defer { Motion.policy = savedPolicy }
        let content = Flipped(frame: NSRect(x: 0, y: 0, width: 400, height: 300)); content.wantsLayer = true
        let window = NSWindow(contentRect: content.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = content
        let transition = ThemeTransition()
        Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in false })
        transition.crossfade(content)
        try expect("Theme change in a hidden window: at once, nothing animated", content.layer?.animation(forKey: kCATransition) == nil)
        Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
        transition.crossfade(content)
        let fade = content.layer?.animation(forKey: kCATransition) as? CATransition
        try expect("Theme change crossfades the content natively in 200 ms, with no image of the window",
                   fade?.type == .fade && fade?.duration == 0.2 && content.subviews.isEmpty)
        Motion.settle(content)
        Motion.policy = MotionPolicy(reduceMotion: { true }, visible: { _ in true })
        transition.crossfade(content)
        try expect("Reduce Motion: a 150 ms crossfade", (content.layer?.animation(forKey: kCATransition) as? CATransition)?.duration == 0.15)
        Motion.settle(content)
        try expect("Settling ends the crossfade", content.layer?.animation(forKey: kCATransition) == nil)
        window.close()
    }

    // Control feedback: every clickable control answers hover and press the same way.
    do {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 300, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        let content = Flipped(frame: NSRect(x: 0, y: 0, width: 300, height: 120)); content.wantsLayer = true
        window.contentView = content
        let button = NSButton(frame: NSRect(x: 20, y: 20, width: 100, height: 28)); button.wantsLayer = true
        content.addSubview(button); settle()
        let feedback = ControlFeedback(button)
        try expect("A control at rest draws no wash", feedback.amount == 0 && feedback.wash() == nil && feedback.wash(.primary) == nil)
        try expect("The feedback tracks the pointer over the whole control by itself",
            button.trackingAreas.contains { $0.owner === feedback && $0.options.contains([.mouseEnteredAndExited, .inVisibleRect]) })

        Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
        feedback.hover(true)
        try expect("Hover starts from rest, not at full strength", feedback.hovering && feedback.amount < 1)
        settle(ControlFeedback.enter / 3)
        let partial = feedback.amount
        try expect("Hover eases in", partial > 0 && partial < 1)
        feedback.hover(false); settle(0.01)
        try expect("Leaving mid-way continues from the drawn amount", feedback.amount <= partial && feedback.amount > 0)
        settle(ControlFeedback.leave + 0.1)
        try expect("Hover eases back to rest", feedback.amount == 0 && feedback.wash() == nil)
        feedback.hover(true); feedback.hover(false); settle(ControlFeedback.enter + 0.1)
        try expect("In and out before a frame stays at rest", !feedback.hovering && feedback.amount == 0)
        feedback.hover(true); settle(ControlFeedback.enter + 0.1)
        try expect("Hover settles at full strength within its duration", feedback.amount == 1 && feedback.strength() > 0)

        let over = feedback.strength(), overPrimary = feedback.strength(.primary)
        feedback.press(true)
        let down = button.layer?.animation(forKey: ControlFeedback.pressKey) as? CABasicAnimation
        try expect("A press deepens the wash at once", feedback.pressed && feedback.strength() > over && feedback.strength(.primary) > overPrimary)
        try expect("A press scales the control down and holds", down?.duration == ControlFeedback.pressDown && down?.fillMode == .forwards && down?.isRemovedOnCompletion == false)
        let scaled = (down?.toValue as? NSValue)?.caTransform3DValue ?? CATransform3DIdentity
        try expect("The press scale is about the centre", abs(scaled.m11 - ControlFeedback.scale(for: button.bounds.size)) < 1e-9
                   && abs(scaled.m41 - button.bounds.width * (1 - scaled.m11) / 2) < 1e-6)
        feedback.press(false)
        let up = button.layer?.animation(forKey: ControlFeedback.pressKey) as? CABasicAnimation
        try expect("Releasing eases back to full size and removes itself",
            !feedback.pressed && up?.duration == ControlFeedback.pressUp && up?.isRemovedOnCompletion == true
            && CATransform3DIsIdentity((up?.toValue as? NSValue)?.caTransform3DValue ?? scaled))
        feedback.press(true); Motion.settle(content)
        try expect("Settling ends a held press scale", button.layer?.animation(forKey: ControlFeedback.pressKey) == nil)
        feedback.press(false)
        try expect("The press scale is tactile on small controls and barely moves wide ones",
            ControlFeedback.scale(for: NSSize(width: 28, height: 28)) == 0.96 && ControlFeedback.scale(for: NSSize(width: 300, height: 40)) == 0.99)

        feedback.hover(false); Motion.settle(content)
        Motion.policy = MotionPolicy(reduceMotion: { true }, visible: { _ in true })
        feedback.hover(true)
        try expect("Reduce Motion: hover changes at once", feedback.amount == 1)
        feedback.press(true)
        try expect("Reduce Motion: a press changes the fill and never scales", feedback.pressed && button.layer?.animation(forKey: ControlFeedback.pressKey) == nil)
        feedback.press(false)
        button.isEnabled = false
        try expect("A disabled control shows no hover or press", feedback.amount == 0 && feedback.wash() == nil && feedback.wash(.primary) == nil)
        button.isEnabled = true; feedback.hover(false)
        try expect("Leaving under Reduce Motion clears at once", feedback.amount == 0)

        Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
        let plain = ControlFeedback(NSButton(frame: NSRect(x: 0, y: 0, width: 40, height: 20)), scales: false)
        let lone = NSButton(frame: NSRect(x: 140, y: 20, width: 60, height: 28)); content.addSubview(lone)
        let still = ControlFeedback(lone, scales: false)
        still.press(true)
        try expect("A control that opts out of the scale only changes its fill", still.pressed && lone.layer?.animation(forKey: ControlFeedback.pressKey) == nil && !plain.pressed)
        still.press(false)
        try expect("Every clickable control takes the pointing hand", feedback.cursor === NSCursor.pointingHand && still.cursor === NSCursor.pointingHand)
        try expect("AppKit reaches the feedback with the selectors it sends to a tracking area's owner",
            ["mouseEntered:", "mouseExited:", "mouseMoved:", "cursorUpdate:"].allSatisfy { feedback.responds(to: NSSelectorFromString($0)) })
        try expect("The feedback keeps the cursor while the pointer moves over its control",
            button.trackingAreas.contains { $0.owner === feedback && $0.options.contains([.cursorUpdate, .mouseMoved]) })
        window.close()
    }

    // Pointer: the hand over what can be clicked, the I-beam where one writes, the arrow elsewhere.
    do {
        final class Clickable: NSView, PointerCursor {
            func pointerCursor(at point: NSPoint) -> NSCursor? { point.x < 50 ? .pointingHand : nil }
        }
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 300, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        let content = Flipped(frame: NSRect(x: 0, y: 0, width: 300, height: 120)); window.contentView = content
        let row = Clickable(frame: NSRect(x: 0, y: 0, width: 100, height: 40)); content.addSubview(row)
        let label = NSTextField(labelWithString: "Tarea"); label.frame = NSRect(x: 10, y: 10, width: 30, height: 16); row.addSubview(label)
        let field = NSTextField(string: ""); field.frame = NSRect(x: 150, y: 10, width: 100, height: 22); content.addSubview(field)
        let point = { (x: CGFloat, y: CGFloat) in content.convert(NSPoint(x: x, y: y), to: nil) }
        try expect("A clickable region takes the hand, through a label drawn on it", Pointer.cursor(in: window, at: point(20, 18)) === NSCursor.pointingHand)
        try expect("Where the region says nothing, the arrow", Pointer.cursor(in: window, at: point(80, 18)) === NSCursor.arrow)
        try expect("A field one can type in takes the I-beam", Pointer.cursor(in: window, at: point(200, 20)) === NSCursor.iBeam)
        field.isEnabled = false
        try expect("A disabled field keeps the arrow", Pointer.cursor(in: window, at: point(200, 20)) === NSCursor.arrow)
        try expect("Empty space keeps the arrow", Pointer.cursor(in: window, at: point(280, 100)) === NSCursor.arrow)
        let send = NSButton(frame: NSRect(x: 60, y: 5, width: 30, height: 30)); row.addSubview(send)
        let sendFeedback = ControlFeedback(send)
        try expect("A control inside a region answers for itself, not the region behind it",
            sendFeedback.cursor === NSCursor.pointingHand && Pointer.cursor(in: window, at: point(75, 20)) === NSCursor.pointingHand)
        send.isEnabled = false
        try expect("A disabled control gives the arrow", Pointer.cursor(in: window, at: point(75, 20)) === NSCursor.arrow)
        window.close()
    }
} catch { failure = String(describing: error) }

let visible = app.windows.filter(\.isVisible).count
let passed = failure == nil && !app.isActive && visible == 0
let report: [String: Any] = ["passed": passed, "checks": results, "error": failure ?? "",
    "verification": ["becameActive": app.isActive], "windowCountVisible": visible,
    "nativeAudio": ["outputMuted": true, "backend": "no audio engine constructed"]]
try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: root.appendingPathComponent("native-module.json"))
if !passed { fputs((failure ?? "Unexpected activation/visible window") + "\n", stderr); exit(1) }

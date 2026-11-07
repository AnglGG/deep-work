import AppKit
import Sessions
import Progress
import MotionSystem
@testable import HistoryUI

/// Entering Historial grows the bars once from the baseline; data and controls are final immediately.
func growthChecks(_ root: URL, _ checks: Checks) throws {
    let saved = Motion.policy
    defer { Motion.policy = saved }
    let directory = root.appendingPathComponent("growth")
    let store = try FixtureStore(directory), clock = Clock(), settings = Settings(directory)
    let sessions = try makeSessions(storage: store, clock: clock)
    try seed(sessions, clock: clock, count: 6)
    let progress = ProgressController(reading: sessions, storage: settings, now: { Date(timeIntervalSince1970: clock.now / 1000) })
    let screen = HistoryScreen(reading: sessions, commands: try makeSessionHistory(reading: sessions), progress: progress)
    let window = NSWindow(contentRect: screen.bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false; window.contentView = screen; screen.layoutSubtreeIfNeeded()
    defer { window.close() }
    let chart = try screen.chart.orThrow()
    Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    screen.isHidden = true; screen.isHidden = false
    let growth = chart.growth
    try checks.expect("Entering Historial grows bars left to right from the baseline",
        growth.count == 7 && growth.allSatisfy { $0 >= 0 && $0 < 1 } && zip(growth, growth.dropFirst()).allSatisfy { $0 >= $1 }
        && chart.subviews.count == 7)
    // Poll in small steps for a frame that has advanced, so a loaded machine cannot overshoot the whole growth.
    var midway = chart.growth
    for _ in 0..<50 where !(midway.first.map { $0 > growth[0] } ?? true) {
        RunLoop.current.run(until: Date().addingTimeInterval(0.01)); midway = chart.growth
    }
    try checks.expect("Bar growth advances while controls stay final", !midway.isEmpty && midway[0] > growth[0] && find(screen, "chart-day-6") != nil)
    // Wait for the end, bounded by the last bar's delay plus the smooth spring and a margin.
    let deadline = Date().addingTimeInterval(MotionSpring.smooth.settlingDuration + Motion.Stagger.bars * 6 + 0.5)
    while (!chart.growth.isEmpty || chart.growthClock.running) && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    try checks.expect("Bar growth settles and releases its timer", chart.growth.isEmpty && !chart.growthClock.running)
    // Leaving Historial mid-growth draws the final bars at once (the shell settles the hidden screen).
    screen.isHidden = true; screen.isHidden = false
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    Motion.settle(screen)
    try checks.expect("Settling the screen mid-growth finishes the bars and stops the clock", chart.growth.isEmpty && !chart.growthClock.running)
    screen.isHidden = true; screen.isHidden = false
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in false })
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    try checks.expect("Hiding the window mid-growth shows final bars and stops the clock", chart.growth.isEmpty && !chart.growthClock.running)
    // The shell shows the tab before refreshing it: bars that arrive just after entering still grow.
    Motion.policy = MotionPolicy(reduceMotion: { false }, visible: { _ in true })
    let loaded = chart.days
    chart.days = []
    screen.isHidden = true; screen.isHidden = false
    chart.days = loaded
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    try checks.expect("Bars loaded right after entering Historial still grow",
        chart.growthClock.running && chart.growth.count == 7 && chart.growth[0] < 1)
    Motion.settle(screen)
    // Historial builds its chart lazily: a chart created while the tab is already shown grows in too.
    let fresh = HistoryChart(days: loaded, dark: false, goal: nil); fresh.frame = chart.frame
    screen.addSubview(fresh)
    try checks.expect("A chart created while Historial is shown grows in", fresh.growthClock.running && fresh.growth.count == 7)
    Motion.settle(fresh); fresh.removeFromSuperview()
    // Re-adding the chart (closing a record editor rebuilds the screen) is not entering Historial: no regrowth.
    chart.removeFromSuperview(); screen.addSubview(chart)
    try checks.expect("Re-adding the chart does not grow the bars again", !chart.growthClock.running && chart.growth.isEmpty)
    Motion.policy = MotionPolicy(reduceMotion: { true }, visible: { _ in true })
    screen.isHidden = true; screen.isHidden = false
    try checks.expect("Reduce Motion shows final bars at once", chart.growth.isEmpty && !chart.growthClock.running)
}

private extension Optional {
    func orThrow() throws -> Wrapped {
        guard let self else { throw NSError(domain: "growth", code: 1) }
        return self
    }
}

import Foundation

extension ShellHost {
    public func start() {
        guard !running else { return }
        running = true
        surfaces = factories.surfaces { [weak self] in self?.perform($0) }
        for surface in surfaces { (surface as? any ShellSoundSurface)?.updateSound(soundPresentation) }
        refresh()
        reconcilePulse()
    }
    func reconcilePulse() {
        guard running else { return }
        let needed = reading.snapshot().active?.deadline != nil || reading.snapshot().active?.phase == "running" || audioNeedsPulse || noticeDeadline != nil || completionDeadline != nil || restUntil != nil || slots.session.needsPulse()
        if needed && pulseSource == nil {
            let source = factories.pulse(); pulseSource = source
            source.start { [weak self] in self?.pulse() }
        } else if !needed { pulseSource?.stop(); pulseSource = nil }
    }
    public func stop() {
        running = false; pulseSource?.stop(); pulseSource = nil
        surfaces.forEach { $0.stop() }; surfaces.removeAll()
    }
    public func pulse() {
        guard !pulsing else { return }
        pulsing = true; defer { pulsing = false }
        do {
            if reading.snapshot().active?.phase == "running" || reading.snapshot().active?.deadline != nil {
                try commands.tick()
                if checkpointOnPulse && clock.now - lastCheckpoint >= 15000 {
                    try commands.checkpoint(); lastCheckpoint = clock.now
                }
            }
            slots.session.pulse()
            if audioNeedsPulse { pollSound() }
            if let deadline = noticeDeadline, clock.now >= deadline { notify("") }
            let interval: Double = windowVisible && applicationActive ? 1000 : 15000
            let render = renderingAllowed && clock.now - lastRender >= interval
            refresh(render: render)
            if render {
                content(destination).refresh(); lastRender = clock.now
            }
        } catch { failed(error) }
    }
    @discardableResult public func suspend() -> Bool { persistPause() }
    @discardableResult public func close() -> Bool {
        guard persistPause() else { return false }
        windowVisible = false; onHide(); return true
    }
    @discardableResult public func prepareTermination() -> Bool {
        guard persistPause() else { return false }
        stop(); return true
    }
    func persistPause() -> Bool {
        do {
            try forceSoundPause()
            if let lifecycleSuspension { try lifecycleSuspension() }
            else {
                if reading.snapshot().active?.phase == "running" { try commands.pause() }
                try commands.checkpoint()
            }
            refresh(); return true
        } catch { failed(error); return false }
    }
    public func foreground() {
        applicationActive = true; pulse(); content(destination).refresh(); onForeground()
    }
    public func reopen() { onShow(); content(destination).refresh(); refresh() }
}

public final class ShellTimerPulse: ShellPulseSource {
    private var timer: Timer?
    public init() {}
    public func start(_ pulse: @escaping () -> Void) {
        stop()
        let timer = Timer(timeInterval: 1, repeats: true) { _ in pulse() }
        timer.tolerance = 0.15
        RunLoop.main.add(timer, forMode: .common); self.timer = timer
    }
    public func stop() { timer?.invalidate(); timer = nil }
    deinit { timer?.invalidate() }
}

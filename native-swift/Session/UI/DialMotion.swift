import AppKit

extension NativeDial {
    func settle(from start: Double, to target: Double) {
        motion?.invalidate()
        guard !reduceMotion, start != target else {
            angle = target
            needsDisplay = true
            return
        }
        let began = ProcessInfo.processInfo.systemUptime
        motion = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let fraction = min(1, (ProcessInfo.processInfo.systemUptime - began) / 0.13)
            self.angle = start + (target - start) * (1 - pow(1 - fraction, 3))
            self.needsDisplay = true
            if fraction == 1 { timer.invalidate(); self.motion = nil }
        }
    }
    func interruptMotion() {
        motion?.invalidate()
        motion = nil
    }
}

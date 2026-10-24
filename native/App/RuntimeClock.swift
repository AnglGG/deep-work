import Foundation

@MainActor
final class RuntimeClock {
    private var timer: Timer?
    private var started = false
    // Keep the existing pulse until the first web status supplies its activity.
    private var hasWork = true
    private let pulse: @MainActor () -> Void

    init(pulse: @escaping @MainActor () -> Void) {
        self.pulse = pulse
    }

    func start() {
        stop()
        started = true
        reconcileTimer()
    }

    func updateActivity(running: Bool, audioPlaying: Bool) {
        hasWork = running || audioPlaying
        reconcileTimer()
    }

    private func reconcileTimer() {
        guard started && hasWork else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        // WebKit can throttle JavaScript timers when its window is occluded.
        // A macOS timer also drives the clock so menu-bar time stays current.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.started, self.hasWork else { return }
                self.pulse()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        started = false
        timer?.invalidate()
        timer = nil
    }
}

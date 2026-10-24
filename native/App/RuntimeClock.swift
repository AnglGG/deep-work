import Foundation

@MainActor
final class RuntimeClock {
    private var timer: Timer?
    private let pulse: @MainActor () -> Void

    init(pulse: @escaping @MainActor () -> Void) {
        self.pulse = pulse
    }

    func start() {
        stop()
        // WebKit can throttle JavaScript timers when its window is occluded.
        // A macOS timer also drives the clock so menu-bar time stays current.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pulse() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}

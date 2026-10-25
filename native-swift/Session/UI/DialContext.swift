import AppKit

extension NativeDial {
    func adjustment(_ visible: Bool, delayed: Bool = false, delay: TimeInterval = 0.35) {
        adjustmentTimer?.invalidate()
        adjustmentTimer = nil
        adjusting = visible
        needsDisplay = true
        if delayed {
            adjustmentTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                self?.adjustment(false)
            }
        }
    }
    func change(_ next: Int, fine: Bool = false) {
        let previous = minutes
        guard previous != next else { return }
        changed?(next)
        guard minutes == next, !fine || next % 5 == 0 else { return }
        feedback([25, 45, 60, 90].contains(next) ? .levelChange : .alignment)
    }
    var adjustmentLabel: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.dateFormat = "HH:mm"
        return "Terminas a las " + formatter.string(from: Date().addingTimeInterval(Double(minutes * 60)))
    }
}

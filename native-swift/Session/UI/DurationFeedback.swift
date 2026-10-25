import AppKit

extension SessionScreen {
    func showDurationError() {
        durationErrorTimer?.invalidate()
        message = "Escribe entre 1 y 1440 minutos"
        refresh()
        durationErrorTimer = Timer.scheduledTimer(withTimeInterval: 3.5, repeats: false) { [weak self] _ in
            guard let self else { return }
            if self.message == "Escribe entre 1 y 1440 minutos" { self.message = ""; self.needsDisplay = true }
            self.durationErrorTimer = nil
        }
    }
}

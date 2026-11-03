import AppKit

extension SystemNotchSurface {
    func observeSpaceChanges() {
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.spaceEpoch += 1; let epoch = self.spaceEpoch
            self.spaceMismatchCount = 0; self.recoveryAttempted = false
            self.update(self.view.state.presentation)
            // A paused session has no ticking pulse; allow AppKit to settle before checking again.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, self.spaceEpoch == epoch, self.panel != nil else { return }
                self.update(self.view.state.presentation)
            }
        }
    }
    func recoverPanelIfNeeded() {
        guard let panel else { return }
        guard spaceRecoveryNeeded(panel) else { spaceMismatchCount = 0; recoveryAttempted = false; return }
        if !recoveryAttempted { spaceMismatchCount += 1 }
        guard spaceMismatchCount >= 2 && !recoveryAttempted else { return }
        recoveryAttempted = true; spaceMismatchCount = 0
        transition?.stop(); transition = nil
        panel.orderOut(nil); panel.contentView = nil; self.panel = nil
    }
}

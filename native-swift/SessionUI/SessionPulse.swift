import AppKit

extension SessionScreen {
    public func pulse() {
        let wasActive = reading.snapshot().active != nil
        do {
            try commands.tick()
            if wasActive && reading.snapshot().active == nil { completeFromCurrentState() }
        } catch { message = "No se ha podido guardar. Mantén la app abierta." }
        if let completionExpires, Date() >= completionExpires, note.isHidden {
            completionID = nil
            self.completionExpires = nil
            message = ""
        }
        refresh()
    }
}

import AppKit

extension SessionScreen {
    public override func draw(_ dirtyRect: NSRect) {
        SessionBackdrop.draw(bounds, dark: dark)
        let muted = SessionStyle.color(dark ? 0.667 : 0.38)
        let compact = bounds.height <= 580
        if chrome == .reference { drawReferenceChrome(muted: muted, compact: compact) }
        let saved = completionID.flatMap { id in reading.records().first { $0.id == id } }
        let notice = !note.isHidden && message == "Guardado" ? "" : message == "Guardado"
            ? "Guardado · " + completionDuration(saved?.elapsedMs ?? 0) : message
        let noticeY = bounds.height - 30
        let besideActions = completionID != nil && note.isHidden
        SessionStyle.text(notice, in: NSRect(x: besideActions ? bounds.midX - 180 : 20,
            y: noticeY, width: besideActions ? 180 : bounds.width - 40, height: 28),
                          size: 11, color: muted, centered: true)
    }
    private func completionDuration(_ ms: Double) -> String {
        if ms < 1000 { return "menos de 1 s" }
        if ms < 60000 { return "\(Int((ms / 1000).rounded())) s" }
        let minutes = Int(ms / 60000)
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }

}

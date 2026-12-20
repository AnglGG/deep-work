import AppKit

/// The notch's undo toast, «Revisar logs · hecha» and its «↶ Deshacer» pill, shared by Tareas' footer and Bloque (where it
/// takes the place of «Después» while it lasts). The wash and the text are drawn; the pill is a real `NotchButton.undo`.
enum NotchUndoToast {
    static let height: CGFloat = 28
    static let strongFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let restFont = NSFont.systemFont(ofSize: 12)
    /// «Revisar logs» and « · hecha»; a notice without a title shows its text alone.
    static func parts(_ notice: ShellNotchUndoNotice) -> (String, String) {
        notice.detail.isEmpty ? (notice.text, "") : (notice.detail, " · " + notice.text)
    }
    /// What VoiceOver reads for the toast: «Revisar logs · hecha».
    static func text(_ notice: ShellNotchUndoNotice) -> String { let (strong, rest) = parts(notice); return strong + rest }
    /// The pill's label: «Deshacer: Revisar logs · hecha», so the button alone says what it reverts.
    static func buttonLabel(_ notice: ShellNotchUndoNotice) -> String { "Deshacer: " + text(notice) }
    /// The width the toast asks for: its text, 8 pt, the pill and 2 pt (callers cap it).
    static func width(_ notice: ShellNotchUndoNotice, pill: CGFloat) -> CGFloat {
        let (strong, rest) = parts(notice)
        let text = ceil((strong as NSString).size(withAttributes: [.font: strongFont]).width)
            + ceil((rest as NSString).size(withAttributes: [.font: restFont]).width) + 2
        return 12 + text + 8 + pill + 2
    }
    /// The pill inside the toast: right-aligned, 2 pt in, 24 tall.
    static func pillFrame(in rect: NSRect, width: CGFloat) -> NSRect {
        NSRect(x: rect.maxX - width - 2, y: rect.minY + 2, width: width, height: 24)
    }
    /// The text's rect inside the toast (for VoiceOver): from the left padding to the pill.
    static func textRect(in rect: NSRect, pillLeft: CGFloat) -> NSRect {
        NSRect(x: rect.minX + 12, y: rect.minY + 6, width: max(0, pillLeft - 8 - rect.minX - 12), height: 16)
    }
    /// The wash and the text, the title first and stronger; the title truncates before what happened does.
    static func draw(_ notice: ShellNotchUndoNotice, in rect: NSRect, pillLeft: CGFloat) {
        Theme.white.withAlphaComponent(0.1).setFill()
        NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        let (strong, rest) = parts(notice), room = textRect(in: rect, pillLeft: pillLeft)
        let restWidth = ceil((rest as NSString).size(withAttributes: [.font: restFont]).width) + 1
        let strongWidth = max(0, min(ceil((strong as NSString).size(withAttributes: [.font: strongFont]).width) + 1, room.width - restWidth))
        NotchText.draw(strong, in: NSRect(x: room.minX, y: room.minY, width: strongWidth, height: room.height), size: 12, weight: .semibold, alpha: 0.9)
        NotchText.draw(rest, in: NSRect(x: room.minX + strongWidth, y: room.minY, width: max(0, room.width - strongWidth), height: room.height),
                       size: 12, weight: .regular, alpha: 0.67)
    }
}

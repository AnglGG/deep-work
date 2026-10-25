import AppShell
import HistoryUI

final class DesktopHistoryNotices {
    weak var host: ShellHost?
    func show(_ text: String, undo: (() -> Void)?, kind: HistoryNoticeKind) {
        if let undo { host?.offerUndo(text, action: undo) }
        else { host?.notify(text, expiresAfter:kind == .error ? nil:3) }
    }
}

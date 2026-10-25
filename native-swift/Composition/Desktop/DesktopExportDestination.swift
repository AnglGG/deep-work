import AppKit
import Progress

/// Only invoked by an explicit export action; the document already produced the bytes.
final class DesktopExportDestination: ProgressExportDestination {
    weak var window: NSWindow?
    var failed: (Error) -> Void = { _ in }
    func write(_ data: Data, suggestedName: String) throws {
        guard let window else { throw CocoaError(.fileWriteUnknown) }
        let panel = NSSavePanel(); panel.nameFieldStringValue = suggestedName
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do { try data.write(to: url, options: .atomic) }
            catch { self?.failed(error) }
        }
    }
}

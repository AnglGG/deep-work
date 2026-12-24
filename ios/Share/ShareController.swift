import PhoneCore
import SwiftUI
import UniformTypeIdentifiers

/// «Compartir → Deep Work»: the app's own field, with the page or the text already on it. The page is never loaded.
final class ShareController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark; view.backgroundColor = .black
        Task {
            let host = UIHostingController(rootView: ShareView(await piece(), agenda: try? Place.store.read()) { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil)
            })
            host.view.backgroundColor = .black; addChild(host); host.view.frame = view.bounds; host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(host.view); host.didMove(toParent: self)
        }
    }
    private func piece() async -> SharedPiece {
        guard let item = extensionContext?.inputItems.first as? NSExtensionItem else { return SharedPiece() }
        func load(_ type: UTType) async -> NSSecureCoding? {
            guard let provider = item.attachments?.first(where: { $0.hasItemConformingToTypeIdentifier(type.identifier) }) else { return nil }
            return try? await provider.loadItem(forTypeIdentifier: type.identifier)
        }
        let page = await load(.url), words = await load(.plainText)
        let url = page as? URL ?? (page as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
        // A text file arrives as its address, not as text: it stays out.
        let text = words as? String ?? (words as? Data).flatMap { String(data: $0, encoding: .utf8) }
        return SharedPiece(url: url, title: item.attributedTitle?.string ?? (text == nil ? item.attributedContentText?.string : nil), text: text)
    }
}

private struct ShareView: View {
    @State var piece: SharedPiece
    /// nil: it could not be read, and what is written would not be saved.
    @State var agenda: Agenda?
    let about: String, close: () -> Void
    @State private var failed = false
    @State private var refused = false
    init(_ piece: SharedPiece, agenda: Agenda?, close: @escaping () -> Void) { _piece = State(initialValue: piece); _agenda = State(initialValue: agenda); about = piece.link?.url.absoluteString ?? piece.text; self.close = close }
    var body: some View {
        Group {
            if let agenda {
                CaptureView(agenda: agenda, now: Place.now, link: $piece.link, text: piece.text, cancel: close, save: { text in
                    Task { do { _ = try await Capturing.save(text, link: piece.link); CaptureView.forget(Place.shared, about); close() } catch { failed = true } }
                }, draft: Place.shared, about: about)
            } else {
                NavigationStack { UnreadView { agenda = try? Place.store.read() }.toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark", action: close) } } }
            }
        }
        .preferredColorScheme(.dark).tint(.white)
        // iOS cannot tell a text file from text before opening this.
        .onAppear { refused = piece == SharedPiece() }
        .alert("Aquí solo entran enlaces y texto", isPresented: $refused) { Button("Vale", action: close) }
        .alert("No se ha podido guardar", isPresented: $failed) {} message: { Text("No se ha cerrado nada: prueba otra vez.") }
    }
}

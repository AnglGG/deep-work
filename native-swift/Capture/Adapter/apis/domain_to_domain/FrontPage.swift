import AppKit

/// What Ángel had in front when he opened the capture: the page of his browser, the message of Mail, the file.
///
/// A private window is never saved: each browser counts only with proof that the window is a normal one.
/// - Chromium (Helium, Chrome) says it: `mode` of its window is «normal» or «incognito».
/// - Firefox (Zen) puts nothing but the page's title on a normal window and adds «— Navegación privada» on a private one
///   (`Tabbrowser.getWindowTitleForBrowser`): a window whose title is exactly its page's is normal, in any language.
/// - Safari says neither, so its page is not taken.
public enum FrontPage {
    static let chromium: Set<String> = ["net.imput.helium", "com.google.Chrome", "org.chromium.Chromium"]
    static let gecko: Set<String> = ["app.zen-browser.zen", "org.mozilla.firefox"]
    static let others: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    /// How long the capture waits for the other app; later, it goes without the link.
    static let patience: TimeInterval = 0.8

    /// Notes which app is in front, now, before the capture takes the keyboard; what it returns reads it apart, off the
    /// main thread. nil: nothing to read (Deep Work itself).
    @MainActor public static func reader() -> (@Sendable () async -> CaptureLink?)? {
        guard let app = NSWorkspace.shared.frontmostApplication, let bundle = app.bundleIdentifier, bundle != Bundle.main.bundleIdentifier else { return nil }
        return reader(bundle, FrontApp(pid: app.processIdentifier))
    }
    static func reader(_ bundle: String, _ app: any FrontAsking, patience: TimeInterval = patience) -> @Sendable () async -> CaptureLink? {
        { @Sendable in
            await withCheckedContinuation { continuation in
                let once = Once(continuation)
                DispatchQueue.global(qos: .userInitiated).async { once.answer(link(bundle, app)) }
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + patience) { once.answer(nil) }
            }
        }
    }

    static func link(_ bundle: String, _ app: any FrontAsking) -> CaptureLink? {
        if chromium.contains(bundle) {
            let window = FrontPath.first("cwin"), tab = window.property("acTa")
            // Asked before and after: the window in front may change in between.
            guard app.ask(window.property("mode")) == "normal", let url = app.ask(tab.property("URL ")) else { return nil }
            let title = app.ask(tab.property("pnam"))
            guard app.ask(window.property("mode")) == "normal" else { return nil }
            return made(url, title)
        }
        if gecko.contains(bundle) {
            guard let window = app.window(pages: true), !window.title.isEmpty else { return nil }
            return window.pages.first { $0.title == window.title }.flatMap { made($0.url, $0.title) }
        }
        if others.contains(bundle) { return nil }
        if bundle == "com.apple.mail" {
            let message = FrontPath.root.property("slct")
            guard let id = app.ask(message.property("meid"))?.trimmingCharacters(in: CharacterSet(charactersIn: "<>")),
                  let safe = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~@$+="))) else { return nil }
            return made("message:%3C" + safe + "%3E", app.ask(message.property("subj")))
        }
        if bundle == "com.apple.finder" {
            let file = FrontPath.root.property("sele")
            return app.ask(file.property("pURL")).flatMap { made($0, nil) }
        }
        // Any other app: the file of its window, when it says so. A page in a browser not known here is not taken.
        guard let document = app.window(pages: false)?.document, document.lowercased().hasPrefix("file:") else { return nil }
        return made(document, nil)
    }
    private static func made(_ url: String, _ title: String?) -> CaptureLink? {
        guard let clean = TaskLink.clean(url) else { return nil }
        let title = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return CaptureLink(url: clean, title: title.isEmpty ? TaskLink.name(clean) : String(title.prefix(200)))
    }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<CaptureLink?, Never>?
    init(_ continuation: CheckedContinuation<CaptureLink?, Never>) { self.continuation = continuation }
    func answer(_ link: CaptureLink?) {
        let waiting = lock.withLock { () -> CheckedContinuation<CaptureLink?, Never>? in defer { continuation = nil }; return continuation }
        waiting?.resume(returning: link)
    }
}

import AppKit
import CaptureDomain
@testable import CaptureAdapter

final class Checks {
    var values: [[String: Any]] = []
    func check(_ name: String, _ result: @autoclosure () throws -> Bool) throws {
        advanced(); let value = try result(); values.append(["name": name, "passed": value])
        if !value { throw NSError(domain: name, code: 1) }
    }
}

/// An app that answers what it is told, in order for the same question.
private final class Double: FrontAsking, @unchecked Sendable {
    var texts: [FrontPath: [String]] = [:], shown: FrontWindow?, wait: TimeInterval = 0, asked = 0
    func ask(_ path: FrontPath) -> String? {
        asked += 1; Thread.sleep(forTimeInterval: wait)
        guard var list = texts[path], let first = list.first else { return nil }
        if list.count > 1 { list.removeFirst(); texts[path] = list }
        return first
    }
    func window(pages: Bool) -> FrontWindow? { asked += 1; return shown.map { pages ? $0 : FrontWindow(title: $0.title, document: $0.document) } }
}
private let window = FrontPath.first("cwin"), tab = window.property("acTa")

func frontChecks(_ checks: Checks) async throws {
    let helium = "net.imput.helium", zen = "app.zen-browser.zen"
    func chrome(_ modes: [String], _ url: String = "https://github.com/a?token=1&b=2") -> Double {
        let app = Double(); app.texts = [window.property("mode"): modes, tab.property("URL "): [url], tab.property("pnam"): ["Mi repositorio"]]; return app
    }
    try checks.check("Helium: the page in front, clean and with its title", FrontPage.link(helium, chrome(["normal"])) == CaptureLink(url: "https://github.com/a?b=2", title: "Mi repositorio"))
    try checks.check("a private window is never taken, nor one that does not say", FrontPage.link(helium, chrome(["incognito"])) == nil && FrontPage.link(helium, chrome([])) == nil)
    try checks.check("nor one that changed to private while it was read", FrontPage.link(helium, chrome(["normal", "incognito"])) == nil)
    try checks.check("pages of the browser itself are not links", FrontPage.link(helium, chrome(["normal"], "chrome://settings")) == nil)
    try checks.check("without the permission there is no link and nothing else", FrontPage.link(helium, Double()) == nil && FrontPage.link(zen, Double()) == nil && FrontPage.link("com.apple.mail", Double()) == nil)

    func fox(_ title: String, _ pages: [(url: String, title: String)]) -> Double { let app = Double(); app.shown = FrontWindow(title: title, pages: pages); return app }
    let page = [(url: "moz-extension://x/", title: "Extensión"), (url: "https://es.wikipedia.org/wiki/Zen", title: "Zen - Wikipedia")]
    try checks.check("Zen: a window titled exactly as its page is a normal one", FrontPage.link(zen, fox("Zen - Wikipedia", page)) == CaptureLink(url: "https://es.wikipedia.org/wiki/Zen", title: "Zen - Wikipedia"))
    try checks.check("anything added to the title, in any language, may be private: not taken", ["Zen - Wikipedia — Navegación privada", "Zen - Wikipedia — Private Browsing", "Zen Browser", ""].allSatisfy { FrontPage.link(zen, fox($0, page)) == nil })
    let safari = Double(); safari.shown = FrontWindow(title: "Banco", document: "https://banco.es/")
    try checks.check("Safari does not say whether it is private: not even asked", FrontPage.link("com.apple.Safari", safari) == nil && safari.asked == 0)

    let mail = Double(), message = FrontPath.root.property("slct")
    mail.texts = [message.property("meid"): ["CAB+x/y=1@mail.gmail.com"], message.property("subj"): ["Factura de noviembre"]]
    try checks.check("Mail: the message, to open it in Mail", FrontPage.link("com.apple.mail", mail) == CaptureLink(url: "message:%3CCAB+x%2Fy=1@mail.gmail.com%3E", title: "Factura de noviembre"))
    let finder = Double(); finder.texts = [FrontPath.root.property("sele").property("pURL"): ["file:///Users/a/Contrato%20final.pdf"]]
    try checks.check("Finder: the file selected, by its name", FrontPage.link("com.apple.finder", finder) == CaptureLink(url: "file:///Users/a/Contrato%20final.pdf", title: "Contrato final.pdf"))
    let preview = Double(); preview.shown = FrontWindow(title: "Contrato", document: "file:///Users/a/c.pdf")
    try checks.check("another app: the file of its window, never its page", FrontPage.link("com.apple.Preview", preview)?.title == "c.pdf" && FrontPage.link("com.otro.navegador", safari) == nil)

    let slow = chrome(["normal"]); slow.wait = 0.3
    let started = Date(), late = await FrontPage.reader(helium, slow, patience: 0.1)()
    let waited = Date().timeIntervalSince(started), quick = await FrontPage.reader(helium, chrome(["normal"]), patience: 2)()
    try checks.check("an app that does not answer in time leaves the capture without a link", late == nil && inTime(waited, under: 0.25) && quick != nil)

    // Permissions: what macOS answers, never asked here.
    let names = [helium: "Helium", zen: "Twilight", "com.apple.mail": "Mail", "com.apple.finder": "Finder"]
    try checks.check("Ajustes lists what is installed and known how to read", SystemFrontPermits.sources { names[$0] }.map(\.name) == ["Finder", "Helium", "Mail", "Twilight y archivos de otras apps"])
    try checks.check("each answer of macOS has its state", [0, -1743, -600, -1744].map { SystemFrontPermits.permit($0) } == [.allowed, .refused, .closed, .askable])

    // What travels, as macOS writes it.
    let event = tab.property("URL ").event(to: NSAppleEventDescriptor(processIdentifier: getpid())).description
    try checks.check("the question is «URL of active tab of window 1»", ["'getd'", "'URL '", "'acTa'", "'cwin'", "'indx'"].allSatisfy(event.contains))
}

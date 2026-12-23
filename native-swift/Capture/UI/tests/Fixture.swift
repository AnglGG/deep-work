import AppKit
@testable import CaptureUI

final class Checks {
    var values: [[String: Any]] = []
    func check(_ name: String, _ result: @autoclosure () throws -> Bool) throws {
        advanced(); let value = try result(); values.append(["name": name, "passed": value])
        // CHECKS_KEEP_GOING lists every failure of a run instead of stopping at the first one.
        if !value { if ProcessInfo.processInfo.environment["CHECKS_KEEP_GOING"] == nil { throw NSError(domain: name, code: 1) }; fputs("✗ " + name + "\n", stderr) }
    }
}

func calendar(_ zone: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!; return c }
func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

let todoist = CaptureDestination(id: "todoist", label: "Todoist")
let budgy = CaptureProject(name: "Budgy", destination: CaptureDestination(id: "notion-budgy", label: "Notion Budgy"))
/// Sunday 8 November 2026, 10:00 in Madrid.
let fixtureContext = CaptureContext(now: instant("2026-11-08T09:00:00Z"), calendar: calendar("Europe/Madrid"),
                                    projects: [budgy, CaptureProject(name: "CutMax", destination: todoist)], defaultDestination: todoist)
let fixtureRows = [
    CaptureRow(id: "1", title: "Llamar a Ana por el presupuesto", detail: "Todoist · CutMax"),
    CaptureRow(id: "2", title: "Llamar al banco", detail: "Notion · Personal"),
    CaptureRow(id: "3", title: "Revisar contrato", detail: "Notion Budgy · Budgy"),
    CaptureRow(id: "4", title: "Preparar llamada con inversores", detail: "Notion Budgy · Budgy"),
]

/// A panel inside its real NSPanel, never ordered front, with the field as first responder.
func makePanel(width: CGFloat = 600, dark: Bool = true) -> (CapturePanel, CapturePanelView) {
    let view = CapturePanelView(width: width, context: fixtureContext, rows: fixtureRows)
    let panel = CapturePanel(content: view)
    panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    view.focusField()
    return (panel, view)
}

/// Types as the field editor would, so the delegate sees the change.
func type(_ text: String, into view: CapturePanelView) {
    let editor = view.field.currentEditor() as! NSTextView
    editor.selectAll(nil); editor.insertText(text, replacementRange: editor.selectedRange())
}

func command(_ selector: Selector, _ view: CapturePanelView) { (view.field.currentEditor() as! NSTextView).doCommand(by: selector) }

func snapshot(_ view: NSView, _ url: URL) throws {
    view.layoutSubtreeIfNeeded(); view.display()
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2), pixelsHigh: Int(view.bounds.height * 2),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = view.bounds.size; view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}

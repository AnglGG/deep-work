import AppKit
import DesktopComposition
import AppShell
@testable import SessionUI

@MainActor func visibleVideoUXChecks(_ desktop: DesktopApplication, _ panel: NSWindow,
                                    _ root: URL, _ check: (String, Bool) throws -> Void) throws {
    for dark in [false, true] {
        desktop.shell.chooseAppearance(dark ? .dark : .light)
        for compact in [false, true] {
            panel.setContentSize(NSSize(width: compact ? 420 : 560, height: compact ? 520 : 660))
            desktop.shell.view.layoutSubtreeIfNeeded()
            let name = "video-ux-\(dark)-\(compact)"
            let field = desktop.session.objective
            let point = field.convert(NSPoint(x: 32, y: field.bounds.midY), to: nil)
            func mouse(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            }
            NSApp.postEvent(mouse(.leftMouseUp), atStart: true)
            field.mouseDown(with: mouse(.leftMouseDown))
            guard let editor = field.currentEditor() as? NSTextView else {
                throw NSError(domain: "Visible objective receives native text input", code: 1)
            }
            editor.selectAll(nil); editor.insertText("Preparar informe de prueba", replacementRange: editor.selectedRange())
            editor.setSelectedRange(NSRange(location: 0, length: 8))
            desktop.refresh()
            try check("Visible objective preserves native input and selection", field.stringValue == "Preparar informe de prueba"
                && editor.selectedRange() == NSRange(location: 0, length: 8))
            RunLoop.current.run(until: Date().addingTimeInterval(0.06))
            _ = try captureFixtureWindow(panel, to: root.appendingPathComponent(name + "-objective.png"))
            clickLocally(find("Editar minutos", in: desktop.session)!)
            let dial = desktop.session.dial
            guard let minutes = dial.editor.currentEditor() as? NSTextView else {
                throw NSError(domain: "Visible minutes receives native text input", code: 1)
            }
            minutes.selectAll(nil); minutes.insertText("81", replacementRange: minutes.selectedRange())
            minutes.setSelectedRange(NSRange(location: 0, length: 1))
            RunLoop.current.run(until: Date().addingTimeInterval(0.06))
            _ = try captureFixtureWindow(panel, to: root.appendingPathComponent(name + "-minutes.png"))
            minutes.keyDown(with: localKey("\r", panel))
            try check("Visible native minutes Return persists", desktop.runtime.sessions.snapshot().configuration.minutes == 81)
            let music = find("♪ Música      ⌄", in: desktop.shell.view)!
            clickLocally(music); RunLoop.current.run(until: Date().addingTimeInterval(0.18))
            desktop.shell.view.closeSound(); RunLoop.current.run(until: Date().addingTimeInterval(0.14))
            try check("Music dismiss returns accessible monochrome focus", panel.firstResponder === music && music.focusRingType == .none)
            _ = try captureFixtureWindow(panel, to: root.appendingPathComponent(name + "-music-focus.png"))
            try check("Video UX fixture remains nonactivating", !NSApp.isActive && !panel.isKeyWindow)
        }
    }
}

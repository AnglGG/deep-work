import AppKit
import DesktopComposition
import NativeApp
import Sessions
import CalendarDomain
import AppShell
@testable import CalendarUI
@testable import SessionUI
@testable import HistoryUI

@MainActor func videoWorkChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    for width in [560,490,420] { for dark in [false,true] {
        let name = "\(dark ? "dark":"light")-\(width)", clock = Clock(), service = CalendarServiceFake()
        let runtime = try NativeRuntime(directory:root.appendingPathComponent(name),clock:clock,service:service)
        try runtime.calendar.configure(enabled:true,destination:"work",visibleIDs:["work"])
        let app = try DesktopApplication(runtime:runtime,clock:clock,engine:Engine(),factories:ShellAdapterFactories(pulse:{ Pulse() }))
        let host = ShellWindowController(host:app.shell,size:NSSize(width:width,height:width == 560 ? 660:width == 490 ? 590:520))
        defer { app.shell.stop() }
        try app.start(); app.shell.chooseAppearance(dark ? .dark:.light); app.shell.navigate(.calendar)
        let calendar = app.calendar
        calendar.menuAction(calendar.menuButton.menu!.items.first { $0.representedObject as? String == "register" }!)
        let editor = calendar.editor!
        let text = editor.title.currentEditor() as! NSTextView
        text.selectAll(nil); text.insertText("Registro manual con un título largo para revisar en el tamaño habitual",replacementRange:text.selectedRange())
        editor.kind.selectItem(at:1)
        editor.start.dateValue = Date(timeIntervalSince1970:clock.now/1000-7200)
        editor.end.dateValue = Date(timeIntervalSince1970:clock.now/1000-3600)
        editor.end.sendAction(editor.end.action,to:editor.end.target)
        try check(name+" manual default follows confirmed interval", Double(editor.effective.stringValue) == 60)
        editor.effective.stringValue = "20"
        editor.controlTextDidChange(Notification(name:NSTextField.textDidChangeNotification,object:editor.effective))
        editor.end.sendAction(editor.end.action,to:editor.end.target)
        try check(name+" explicit effective time survives interval refresh", editor.effective.stringValue == "20")
        app.shell.view.layoutSubtreeIfNeeded()
        try snapshot(app.shell.view,root.appendingPathComponent(name+"-manual-editor.png"))
        clickLocally(editor.controls[0]); app.shell.view.layoutSubtreeIfNeeded()
        try check(name+" native manual save reaches single durable owner", calendar.editor == nil && runtime.sessions.records().count == 1 && runtime.sessions.records()[0].kind == "shallow")
        try check(name+" lane and progress consume effective time", runtime.calendar.segments.first?.elapsedMs == 1200000 && (try runtime.progress.snapshot()).totalMs == 1200000)
        let id = runtime.sessions.records()[0].id
        calendar.registerWork(); let overlap = calendar.editor!
        overlap.title.stringValue = "Overlapping entry"; overlap.start.dateValue = editor.start.dateValue; overlap.end.dateValue = editor.end.dateValue; overlap.effective.stringValue = "20"
        app.shell.view.layoutSubtreeIfNeeded(); clickLocally(overlap.controls[0])
        try check(name+" overlap preserves draft and avoids double counting", calendar.editor === overlap && !overlap.message.isEmpty && runtime.sessions.records().count == 1)
        try snapshot(app.shell.view,root.appendingPathComponent(name+"-manual-overlap.png"))
        overlap.cancelOperation(nil)
        try check(name+" cancel restores calendar focus", calendar.editor == nil && host.window.firstResponder === calendar)
        try runtime.calendar.undo(); try check(name+" calendar undo removes exact manual identity", runtime.sessions.records().isEmpty)
        let removed = try runtime.history.register(ManualWork(id:id,start:CalendarDates.text(editor.start.dateValue),end:CalendarDates.text(editor.end.dateValue),kind:"shallow",objective:editor.title.stringValue,elapsedMs:1200000))
        app.shell.navigate(.history); app.history.refresh(); app.shell.view.layoutSubtreeIfNeeded()
        try check(name+" history uses simple rows without objective grouping", app.history.content.subviews.compactMap { $0 as? HistoryRow }.count == 1 && !app.history.content.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue == "Por objetivo" })
        try snapshot(app.shell.view,root.appendingPathComponent(name+"-manual-history.png"))
        _ = try runtime.history.undo(removed)
        try videoPlanChecks(app,service,clock,check)
        app.shell.navigate(.session); app.shell.view.layoutSubtreeIfNeeded()
        try typeObjectiveLocally(app,"Objetivo que se conserva",check)
        let background = NSEvent.mouseEvent(with:.leftMouseDown,location:app.session.convert(NSPoint(x:8,y:100),to:nil),modifierFlags:[],timestamp:1,windowNumber:host.window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        app.session.mouseDown(with:background)
        try check(name+" background blur preserves objective and ends selection", app.session.objective.stringValue == "Objetivo que se conserva" && app.session.objective.currentEditor() == nil)
        try snapshot(app.shell.view,root.appendingPathComponent(name+"-session.png"))
        try check(name+" matrix stays hidden and inactive", !host.window.isVisible && !NSApp.isActive)
    }}
}

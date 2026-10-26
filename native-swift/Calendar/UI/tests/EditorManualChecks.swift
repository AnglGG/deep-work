import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

extension EditorHistoryPort: CalendarWorkRecording {
    func register(id:String,start:String,end:String,kind:String,title:String,elapsedMs:Double) throws {
        receipt = try history.register(ManualWork(id:id,start:start,end:end,kind:kind,objective:title,elapsedMs:elapsedMs))
    }
}
func editorManualChecks(_ checks:Checks) throws {
    let storage = MemorySettings(), service = Service(), clock = Clock(), sessions = try makeSessions(storage:MemorySessions(),clock:clock)
    let port = try EditorHistoryPort(sessions)
    let calendar = try CalendarController(storage:storage,deletions:storage,service:service,reading:sessions,metadata:sessions,segmentEditing:port,recording:port,clock:{ Date(timeIntervalSince1970:clock.now/1000) })
    calendar.refresh(); let screen = CalendarScreen(controller:calendar)
    let window = NSWindow(contentRect:screen.bounds,styleMask:.borderless,backing:.buffered,defer:false)
    window.isReleasedWhenClosed = false; window.contentView = screen
    screen.registerWork(); let editor = screen.editor!
    editor.title.stringValue = "Trabajo manual"
    editor.start.dateValue = Date(timeIntervalSince1970:clock.now/1000-3600)
    editor.end.dateValue = Date(timeIntervalSince1970:clock.now/1000-600)
    editor.intervalChanged(); editor.effective.stringValue = "12"; editor.followsInterval = false; editor.save()
    try checks.check("Manual save keeps explicitly entered effective minutes and focuses new identity", screen.editor == nil && sessions.records().first?.elapsedMs == 720000 && window.firstResponder === screen.editorNode() && service.writes == 0)
    try calendar.undo(); screen.refresh()
    try checks.check("Manual undo removes registered work without external write", sessions.records().isEmpty && service.writes == 0)
    try sessions.start(objective:"En curso"); screen.refresh()
    let open = calendar.segments.first { $0.open }!
    screen.openEditor(open.event,segment:open); let readonly = screen.editor!
    readonly.save()
    try checks.check("Open segment offers cancel only and cannot be saved", !readonly.title.isEnabled && !readonly.start.isEnabled && !readonly.end.isEnabled && !readonly.controls[0].isEnabled && readonly.controls[2].isHidden && screen.editor === readonly)
    screen.closeEditor()
    try checks.check("Manual fixture hidden and inactive", !window.isVisible && !NSApp.isActive)
}

import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

final class EditorHistoryPort: CalendarSegmentEditing {
    let sessions: any SessionsAPI, history: any SessionHistoryCommands
    var receipt: HistoryReceipt?
    init(_ sessions: any SessionsAPI) throws { self.sessions = sessions; history = try makeSessionHistory(reading:sessions) }
    func edit(sessionID:String,index:Int,title:String,start:String,end:String,expectedVersion:String) throws {
        let record = sessions.records().first { $0.id == sessionID }!
        receipt = try history.editSegment(id:sessionID,index:index,expected:record,start:start,end:end,objective:title)
    }
    func delete(sessionID:String,index:Int,expectedVersion:String) throws {
        let record = sessions.records().first { $0.id == sessionID }!
        receipt = try history.deleteSegment(id:sessionID,index:index,expected:record)
    }
    func undo() throws { if let receipt { _ = try history.undo(receipt) } }
}
func editorSegmentChecks(_ checks:Checks) throws {
    let storage = MemorySettings(), service = Service(), clock = Clock(), store = MemorySessions()
    let first = event(); var second = event("Segundo",offset:7200); second.eventID = "second"
    store.archive = SessionsArchive(configuration:SessionConfiguration(),active:nil,records:try visualRecords(first,second))
    let sessions = try makeSessions(storage:store,clock:clock), port = try EditorHistoryPort(sessions)
    let calendar = try CalendarController(storage:storage,deletions:storage,service:service,reading:sessions,metadata:sessions,segmentEditing:port,clock:{ Date(timeIntervalSince1970:clock.now/1000) })
    calendar.refresh()
    let screen = CalendarScreen(controller:calendar), window = NSWindow(contentRect:screen.bounds,styleMask:.borderless,backing:.buffered,defer:false)
    window.isReleasedWhenClosed = false; window.contentView = screen
    let before = sessions.records()[0], entry = calendar.segments[0]
    screen.openEditor(entry.event,segment:entry); screen.layoutSubtreeIfNeeded()
    let editor = screen.editor!; editor.title.stringValue = "Cancelado"; editor.end.dateValue.addTimeInterval(600)
    try checks.check("Closed segment omits planning rows and shrinks to content", editor.rows.count == 3 && editor.preferredHeight < 380)
    editor.controls[1].performClick(nil)
    try checks.check("Cancel closed segment leaves session data intact and returns identity focus", sessions.records()[0] == before && window.firstResponder === screen.editorNode())
    screen.openEditor(entry.event,segment:entry); let saved = screen.editor!
    saved.title.stringValue = "Nombre corregido"; saved.end.dateValue.addTimeInterval(600)
    let command = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:.command,timestamp:1,windowNumber:window.windowNumber,context:nil,characters:"\r",charactersIgnoringModifiers:"\r",isARepeat:false,keyCode:36)!
    saved.keyDown(with:command)
    let after = sessions.records().first { $0.id == entry.sessionID }!
    try checks.check("Saving closed segment preserves effective time and returns updated block focus", screen.editor == nil && after.objective == "Nombre corregido" && after.elapsedMs == before.elapsedMs && window.firstResponder === screen.editorNode())
    try calendar.undo(); screen.refresh()
    try checks.check("Segment undo restores original interval and title", sessions.records()[0].objective == before.objective && sessions.records()[0].segments == before.segments)
    screen.openEditor(calendar.segments[0].event,segment:calendar.segments[0]); screen.editor!.remove(); screen.editor!.remove()
    try checks.check("Segment delete stays on transactional path", calendar.segments.count == 1 && screen.editor == nil)
    try calendar.undo(); screen.refresh()
    try checks.check("Deleted segment undo restores block", calendar.segments.count == 2)
    try checks.check("Segment fixture stays hidden and inactive", !window.isVisible && !NSApp.isActive)
}

extension MemorySessions: SessionManualWorkStorage {
    func commitHistory(_ value:SessionsArchive, mutation:SessionHistoryMutation, expectedBefore:SessionRecord?) throws {
        guard archive.records.first(where: { $0.id == mutation.before?.id }) == expectedBefore else { throw HistoryFailure.conflict }
        archive = value
    }
    func commitManual(_ value:SessionsArchive, mutation:SessionHistoryMutation, expectedArchive:SessionsArchive) throws {
        guard archive.records == expectedArchive.records else { throw HistoryFailure.conflict }; archive = value
    }
}

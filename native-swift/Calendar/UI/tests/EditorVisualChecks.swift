import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

func editorVisualChecks(_ root:URL,_ checks:Checks) throws {
    for dark in [false,true] { for size in [NSSize(width:420,height:520),NSSize(width:560,height:660),NSSize(width:1100,height:800)] {
        let storage = MemorySettings(), service = Service(), clock = Clock(), store = MemorySessions(), first = event()
        var second = event("Otro",offset:7200); second.eventID = "second"
        service.events = [first]; store.archive = SessionsArchive(configuration:SessionConfiguration(),active:nil,records:try visualRecords(first,second))
        let sessions = try makeSessions(storage:store,clock:clock), calendar = try controller(storage,service,sessions,clock)
        calendar.refresh(); let screen = CalendarScreen(controller:calendar,size:size,dark:dark)
        let window = NSWindow(contentRect:screen.bounds,styleMask:.borderless,backing:.buffered,defer:false)
        window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named:dark ? .darkAqua:.aqua); window.contentView = screen
        screen.layoutSubtreeIfNeeded(); screen.scroll.contentView.scroll(to:NSPoint(x:0,y:13*64))
        let name = "editor-\(dark ? "dark":"light")-\(Int(size.width))"
        func capture(_ suffix:String) throws {
            screen.layoutSubtreeIfNeeded(); let editor = screen.editor!
            try snapshot(screen,root.appendingPathComponent(name+suffix+".png"))
            try checks.check(name+suffix+" contained within useful calendar area", screen.scroll.frame.contains(editor.frame))
            try checks.check(name+suffix+" fixed primary footer remains visible", editor.controls[0].frame.maxY <= editor.bounds.height && editor.viewport.frame.maxY <= editor.controls[0].frame.minY)
            let focus = (editor.rows.map { $0.1 }+editor.controls).filter { !$0.isHidden && $0.isEnabled }
            try checks.check(name+suffix+" focus cycle only contains enabled visible controls", focus.allSatisfy { view in focus.contains { $0 === view.nextKeyView } })
        }
        let segment = calendar.segments[0]; screen.openEditor(segment.event,segment:segment); try capture("-short"); screen.closeEditor()
        screen.openEditor(first); try capture("-plan")
        if size.width == 1100 {
            let anchor = screen.editorNode()!.convert(screen.editorNode()!.bounds,to:screen).intersection(screen.scroll.frame)
            try checks.check(name+" plan anchored beside visible block", screen.editor!.frame.minX > anchor.maxX)
        }
        screen.editor!.message = String(repeating:"El bloque ha cambiado fuera. Conservamos tu borrador para revisarlo. ",count:4)
        screen.layoutEditor(); try capture("-error-long")
        let error = screen.editor!.labels.first { $0.stringValue.contains("Conservamos tu borrador") }!
        try checks.check(name+" error is visible without moving focus", error.frame.minY < screen.editor!.viewport.frame.height)
        screen.closeEditor()
        screen.openEditor(nil); try capture("-new"); screen.closeEditor()
        screen.openEditor(first); screen.editor!.end.dateValue.addTimeInterval(2*86400); screen.editor!.intervalChanged()
        try capture("-multiday"); screen.closeEditor()
        screen.openEditor(nil,manual:true); try capture("-manual"); screen.closeEditor()
        // A block at the right edge uses left placement and clamps at the bottom.
        if size.width == 1100 {
            screen.scroll.contentView.scroll(to:NSPoint(x:0,y:9*64))
            screen.openEditor(segment.event,segment:segment); try capture("-left-edge")
            let anchor = screen.editorNode()!.convert(screen.editorNode()!.bounds,to:screen).intersection(screen.scroll.frame)
            try checks.check(name+" actual block uses left placement", screen.editor!.frame.maxX < anchor.minX)
            screen.closeEditor()
            var multiday = first; multiday.eventID = "multiday"
            multiday.start = CalendarDates.text(Date(timeIntervalSince1970:clock.now/1000+9*3600))
            multiday.end = CalendarDates.text(Date(timeIntervalSince1970:clock.now/1000+21*3600))
            multiday.originalStart = multiday.start
            service.events = [multiday]; calendar.setRange(CalendarDates.parse(first.start)!,week:true)
            screen.refresh(); screen.scroll.contentView.scroll(to:NSPoint(x:0,y:9*64))
            screen.openEditor(multiday); try capture("-week-multiday")
            try checks.check(name+" multi-day identity anchors to visible day fragment", screen.editorNode()!.frame.minY == screen.timeline.header)
            screen.closeEditor()
        }
        try checks.check(name+" fixture hidden and inactive", !window.isVisible && !NSApp.isActive)
    } }
}

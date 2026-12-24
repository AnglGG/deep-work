import AppKit
@testable import PlannerUI

func interactionChecks(_ checks:Checks)throws{
    let view=PlannerView(state:state(.day));view.frame=NSRect(x:0,y:0,width:900,height:640)
    let window=host(view)
    var ranges:[(PlannerMode,Date)]=[],started:[String]=[],created:[(Date,Date)]=[]
    var titles:[(String,Bool)]=[],dropped:[(String,Date)]=[],changed:[(String,Date,Date)]=[]
    view.onRangeChange={ranges.append(($0,$1))};view.onStart={started.append($0)}
    view.onCreateBlock={created.append(($0,$1));titles.append(($2,$3))};view.onDropTask={dropped.append(($0,$1))}
    view.onChangeBlock={changed.append(($0,$1,$2))}
    let grid=view.grid
    func center(_ id:String)->NSPoint{let f=grid.itemViews[id]!.frame;return NSPoint(x:f.midX,y:f.minY+min(20,f.height/2))}
    func point(hour:Double,day:Int=0)->NSPoint{NSPoint(x:grid.geometry.columnX(day)+grid.geometry.columnWidth*0.9,y:grid.geometry.y(hour:hour))}

    // ▶ on hover, only where it can still begin.
    let block=grid.itemViews["design"]!
    try checks.check("▶ hidden until hover",block.play!.isHidden)
    grid.mouseMoved(with:mouse(.mouseMoved,grid,center("design")))
    try checks.check("▶ appears on hover, never on a block whose hours passed",!block.play!.isHidden && { grid.hover(id:"paper");defer{grid.hover(id:"design")};return grid.itemViews["paper"]!.play!.isHidden }())
    block.play!.performClick(nil)
    try checks.check("▶ starts the block",started==["design"])
    grid.mouseMoved(with:mouse(.mouseMoved,grid,center("tutor")))
    try checks.check("events get no ▶",block.play!.isHidden && grid.itemViews["tutor"]!.play==nil)
    // VoiceOver's press is a click (it opens the card); starting is the explicit custom action.
    try checks.check("VoiceOver actions for blocks: press opens (selects), «Empezar bloque» starts",block.accessibilityCustomActions()?.map(\.name)==["Empezar bloque"]
        && block.accessibilityPerformPress() && started==["design"] && view.selectedID=="design"
        && block.accessibilityCustomActions()![0].handler!() && started==["design","design"])
    grid.select(nil)
    try checks.check("tooltip keeps the whole title",grid.itemViews["sem"]!.toolTip?.hasPrefix("Estudiar Voz · ejercicios del tema 4") == true)

    // Create: double click on a free slot, or drag across free time.
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:13.6),clicks:2));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:13.6),clicks:2))
    try checks.check("double click opens a one-hour draft that waits for its title",created.isEmpty && grid.draft?.start==at(13.5) && grid.draft?.end==at(14.5) && !grid.draftField.isHidden && !grid.draftHint.isHidden)
    grid.draftTitle="Llamar a mamá";grid.commitDraft(more:false)
    try checks.check("↵ creates it with the typed title",created.count==1 && created[0].0==at(13.5) && created[0].1==at(14.5) && titles[0]==("Llamar a mamá",false) && grid.draft==nil)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:13.25)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,point(hour:14.7)))
    try checks.check("drag shows a draft",{if case .create? = grid.gesture{return true};return false}())
    grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:14.7)))
    try checks.check("drag drafts start and end",grid.draft?.start==at(13.25) && grid.draft?.end==at(14.75))
    grid.commitDraft(more:false)
    try checks.check("an empty title creates nothing",created.count==1 && grid.draft==nil)
    grid.beginDraft(at(13.5),at(14.5));grid.draftTitle="A medias";NotificationCenter.default.post(name:NSApplication.willTerminateNotification,object:nil)
    try checks.check("⌘Q with a title half written creates it, as a click somewhere else",created.count==2 && titles[1]==("A medias",false) && grid.draft==nil);created.removeLast();titles.removeLast()
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:13.25)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,point(hour:14.7)));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:14.7)))
    grid.commitDraft(more:true)
    try checks.check("⌘↵ asks for the full editor even untitled",created.count==2 && created[1].0==at(13.25) && created[1].1==at(14.75) && titles[1]==("",true))
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:16.1),clicks:2));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:16.1),clicks:2))
    grid.cancel()
    try checks.check("esc drops the draft",grid.draft==nil && grid.draftField.isHidden && created.count==2)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour:14)));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour:14)))
    try checks.check("a single click creates nothing",created.count==2)

    // Move and resize own blocks; foreign events stay read-only.
    let designFrame=grid.itemViews["design"]!.frame
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:designFrame.midX,y:designFrame.minY+20)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:designFrame.midX,y:designFrame.minY+20+grid.geometry.hourHeight)))
    try checks.check("moving shows the block at once",abs(grid.itemViews["design"]!.frame.minY-(designFrame.minY+grid.geometry.hourHeight))<0.5)
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:designFrame.midX,y:designFrame.minY+20+grid.geometry.hourHeight)))
    try checks.check("move reports new start and end",changed.count==1 && changed[0].0=="design" && changed[0].1==at(19) && changed[0].2==at(20.5))
    let moved=grid.itemViews["design"]!.frame,bottom=moved.maxY-2
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:moved.midX,y:bottom)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:moved.midX,y:bottom+grid.geometry.hourHeight/2)))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:moved.midX,y:bottom+grid.geometry.hourHeight/2)))
    try checks.check("resize from the bottom edge",changed.count==2 && changed[1].1==at(19) && changed[1].2==at(21))
    let grown=grid.itemViews["design"]!.frame,top=grown.minY+2
    try checks.check("both edges of an own block offer resizing",grid.edge(at:NSPoint(x:grown.midX,y:top))==true
        && grid.edge(at:NSPoint(x:grown.midX,y:grown.maxY-2))==false && grid.edge(at:NSPoint(x:grown.midX,y:grown.midY))==nil)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:grown.midX,y:top)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:grown.midX,y:top-grid.geometry.hourHeight/2)))
    try checks.check("resizing from the top shows the new start at once",grid.itemViews["design"]!.frame.minY<grown.minY-18
        && abs(grid.itemViews["design"]!.frame.maxY-grown.maxY)<0.5)
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:grown.midX,y:top-grid.geometry.hourHeight/2)))
    try checks.check("resize from the top edge moves only the start",changed.count==3 && changed[2].1==at(18.5) && changed[2].2==at(21))
    var odd=view.state;odd.items[odd.items.firstIndex{$0.id=="design"}!].end=at(21+10.0/60);view.update(odd)
    let oddFrame=grid.itemViews["design"]!.frame
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:oddFrame.midX,y:oddFrame.minY+2)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:oddFrame.midX,y:oddFrame.maxY)))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:oddFrame.midX,y:oddFrame.maxY)))
    try checks.check("a top edge dragged past the end stops on the grid and keeps the end's minutes",changed.count==4
        && changed[3].1==at(20.75) && changed[3].2==at(21+10.0/60))
    grid.mouseDown(with:mouse(.leftMouseDown,grid,center("tutor")))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:center("tutor").x,y:center("tutor").y+120)))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:center("tutor").x,y:center("tutor").y+120)))
    try checks.check("foreign event is read-only",changed.count==4 && grid.itemViews["tutor"]!.frame.minY==grid.geometry.y(hour:15)+grid.geometry.air/2)

    // Drop a task from the tasks column.
    let pasteboard=NSPasteboard(name:NSPasteboard.Name("planner-drop-\(ProcessInfo.processInfo.processIdentifier)"))
    pasteboard.clearContents();pasteboard.writeObjects([PlannerPasteboard.item(taskID:"todoist:42")])
    var previews = 0
    view.previewDrop = { id, start, _ in
        previews += 1
        return PlannerDropPreview(start: start, end: start.addingTimeInterval(75 * 60), action: id)
    }
    grid.showDrop(at: point(hour: 16.1), taskID: "todoist:42")
    grid.showDrop(at: point(hour: 16.1), taskID: "todoist:42")
    try checks.check("Motion inside one slot uses one preview", previews == 1 && grid.dropPreview?.end == at(17.25))
    grid.draggingExited(nil)
    try checks.check("Cancel clears the proposal without writing", grid.dropPreview == nil && dropped.isEmpty)
    grid.showDrop(at: point(hour: 16.1), taskID: "todoist:42")
    try checks.check("drop indicator at the snapped time",grid.dropTime==at(16))
    try checks.check("dropped task gives its id and start",grid.acceptDrop(pasteboard,at:point(hour:16.1)) && dropped.count==1 && dropped[0].0=="todoist:42" && dropped[0].1==at(16) && grid.dropTime==nil)
    pasteboard.clearContents();pasteboard.setString("text",forType:.string)
    try checks.check("other drags are refused",!grid.acceptDrop(pasteboard,at:point(hour:16)) && dropped.count==1)
    pasteboard.releaseGlobally()

    // Range: ⌘← ⌘→, ⌘T and ⌘1–3 (the window's keys).
    view.step(1)
    try checks.check("⌘→ moves one day",ranges.last!.0 == .day && ranges.last!.1==at(0,day:1) && view.rangeTitle=="Martes, 10 de noviembre")
    view.select(.week)
    try checks.check("Semana opens the week of the anchor",ranges.last!.0 == .week && ranges.last!.1==at(0) && view.state.mode == .week)
    view.step(1)
    try checks.check("⌘→ moves one week",ranges.last!.1==at(0,day:7))
    view.goToToday()
    try checks.check("⌘T returns to this week",ranges.last!.0 == .week && ranges.last!.1==at(0))
    view.select(.threeDays)
    try checks.check("3 días start today",ranges.last!.0 == .threeDays && ranges.last!.1==at(0) && view.grid.geometry.days.count==3)

    // Week layout stays well under a frame.
    var busy=state(.week);busy.items=[]
    for day in 0..<7{for i in 0..<18{
        let hour:Double=7+Double(i)*0.75,kind:PlannerItem.Kind=i%3==0 ? .event:.block
        let session:DateInterval?=i%2==0 ? span(hour,hour+1,day:day):nil
        busy.items.append(PlannerItem(id:"x\(day)-\(i)",kind:kind,title:"Bloque \(i) con un título largo",start:at(hour,day:day),end:at(hour+1.5,day:day),
            session:session,realMinutes:50))
    }}
    var times:[Double]=[]
    for _ in 0..<7{let start=Date();view.update(busy);view.display();times.append(Date().timeIntervalSince(start)*1000)}
    let median=times.sorted()[3]
    checks.values.append(["name":"week layout and draw median ms","value":median,"passed":true])
    try checks.check("week of 126 items updates and draws under 16 ms (\(String(format:"%.1f",median)) ms)",inTime(median,under:16))
    let bare=PlannerView(state:state(.threeDays));bare.frame=NSRect(x:0,y:0,width:900,height:600)
    let bareWindow=host(bare)
    try checks.check("a low window scrolls and opens four hours before now",bare.grid.geometry.hourHeight==PlannerGeometry.minimumHourHeight
        && bare.grid.frame.height>bare.scroll.frame.height && abs(bare.position-(bare.grid.geometry.y(hour:9)-PlannerGeometry.topPadding))<1)
    bare.select(.week);bare.scroll(toHour: 7)
    let topBefore = bare.position
    bare.header.onDay(at(0, day: 2))
    try checks.check("Zoom to Wednesday without losing the hour \(bare.state.mode) \(bare.state.anchor) \(topBefore) → \(bare.position)", bare.state.mode == .day && bare.state.anchor == at(0, day: 2) && abs(bare.grid.geometry.hour(y: bare.position + 12) - 7) < 0.05)
    bare.select(.week)
    try checks.check("Return to the same week and hour", bare.state.anchor == at(0) && abs(bare.position - topBefore) < 2)
    try checks.check("Narrow event names never collapse into punctuation", PlannerText.compactTitle("Revisar informe", width: 18, font: PlannerText.titleFont) == "RI"
        || PlannerText.compactTitle("Revisar informe", width: 18, font: PlannerText.titleFont) == "R")
    var morning = sem, later = mail, other = design
    morning.title = "Informe"; later.title = "Informe"; other.title = "Informe"
    later.parts = [PlannerBlockPart(id: "todoist:1", title: "Informe")]
    bare.update(state(.day, items: [morning, later, other]))
    bare.relatedTask = "todoist:1"
    let marked = Set(bare.grid.itemViews.values.filter(\.related).map { $0.item.id })
    try checks.check("One task marks all and only its blocks, including shared blocks", marked == ["sem", "mail"])
    bare.relatedTask = nil
    try checks.check("Clearing the link leaves no selection", !bare.grid.itemViews.values.contains(where: \.related) && bare.grid.selectedID == nil)
    try checks.check("hidden fixture",!bareWindow.isVisible)
    try checks.check("hidden fixture",!window.isVisible && !NSApp.isActive)
}

import AppKit
@testable import PlannerUI

/// Round 10 of the audit: a short block that cannot show every task keeps a row for the active one (list order kept,
/// the stored list untouched); double click and drag-to-create stop at every busy item (Google meetings included, a
/// finished block at its session's end), ⇧ at the press or during the drag overlaps on purpose; a finished block's
/// worked part opens its card on one or two clicks and never moves or resizes; VoiceOver hears a finished block's freed
/// hours and a running block's active task; lanes follow `occupiedEnd`, so a block made in freed hours keeps the width.
func roundTenChecks(_ root:URL,_ checks:Checks)throws{
    let folder=root.appendingPathComponent("ronda10",isDirectory:true)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    try activeRowChecks(folder,checks)
    try busySpanChecks(folder,checks)
    try workedPartChecks(checks)
    try voiceChecks(checks)
    try freedLaneChecks(folder,checks)
}

private let tasks=["Revisar la PR de pagos","Responder a Marta","Práctica 4 · Bases de datos","Conectar pagos con Stripe","Preparar la demo"]
private func parts(active:Int?)->[PlannerBlockPart]{
    tasks.enumerated().map{PlannerBlockPart(id:"t\($0.offset)",title:$0.element,done:$0.offset==0,active:$0.offset==active)}
}
/// One hour under way (13:00 – 14:00, now 13:30), five tasks, the fourth active.
private func shortRunning(active:Int?=3)->PlannerItem{
    var item=PlannerItem(id:"run",kind:.block,title:"Bloque corto",start:at(13),end:at(14),depth:.deep,editable:true)
    item.active=true;item.session=span(13,13.5);item.parts=parts(active:active);return item
}
/// Finished at 12:00 (session 11:00 – 12:00) though planned until 12:45.
private func earlyBlock()->PlannerItem{
    var item=PlannerItem(id:"past",kind:.block,title:"Correo y avisos",start:at(11),end:at(12.75),depth:.shallow,editable:true)
    item.finished=true;item.resumable=true;item.session=span(11,12);item.realMinutes=60;return item
}
private func googleMeeting(_ a:Double,_ b:Double,id:String="meet")->PlannerItem{
    PlannerItem(id:id,kind:.event,title:"Reunión con Marta",start:at(a),end:at(b),editable:false,account:"CutMax")
}
private func shot(_ view:NSView,_ url:URL)throws{
    view.layoutSubtreeIfNeeded()
    let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:rep)
    try rep.representation(using:.png,properties:[:])!.write(to:url)
}
private func press(_ type:NSEvent.EventType,_ view:NSView,_ point:NSPoint,flags:NSEvent.ModifierFlags=[],clicks:Int=1)->NSEvent{
    NSEvent.mouseEvent(with:type,location:view.convert(point,to:nil),modifierFlags:flags,timestamp:0,windowNumber:view.window!.windowNumber,
        context:nil,eventNumber:0,clickCount:clicks,pressure:type == .leftMouseUp ? 0:1)!
}

/// 1. The rows a block keeps when they overflow: the first ones, then the active one, then «+N».
private func activeRowChecks(_ folder:URL,_ checks:Checks)throws{
    let list=parts(active:3)
    let ids={(count:Int) in PlannerBands.shown(list,count:count).map(\.id)}
    try checks.check("r10 rows: with room for 1, 2 or 3 rows the active fourth task takes the last one, the rest keep their order [\(ids(1)) \(ids(2)) \(ids(3))]",
        ids(1)==["t3"] && ids(2)==["t0","t3"] && ids(3)==["t0","t1","t3"])
    try checks.check("r10 rows: an active task already in view, no active task, or room for all: the plain prefix",
        PlannerBands.shown(parts(active:1),count:2).map(\.id)==["t0","t1"] && PlannerBands.shown(parts(active:nil),count:2).map(\.id)==["t0","t1"]
        && PlannerBands.shown(list,count:5).map(\.id)==["t0","t1","t2","t3","t4"] && PlannerBands.shown(list,count:0).isEmpty)
    let area=NSRect(x:0,y:0,width:200,height:PlannerBands.height(2)+PlannerBands.moreLine+2)
    let laid=PlannerBands.layout(list,in:area)
    try checks.check("r10 rows: layout keeps the active row and counts the rest under «+N» [\(laid.bands.map(\.part.id)) +\(laid.more)]",
        laid.bands.map(\.part.id)==["t0","t3"] && laid.more==3 && laid.moreRect != nil)
    for (name,dark) in [("light",false),("dark",true)]{
        let item=shortRunning()
        let (view,window)=scenePlanner(dark:dark,items:[item,sceneBlock])
        view.scroll(toHour:12)
        let grid=view.grid,run=grid.itemViews["run"]!
        let shown=run.bandLayout?.bands.bands.map(\.part.id) ?? []
        try checks.check(name+" r10 rows: the one-hour running block (\(Int(run.frame.height)) pt) shows its active fourth task, the stored list untouched [\(shown) +\(run.bandLayout?.bands.more ?? -1)]",
            run.frame.height<62 && shown.contains("t3") && shown.last=="t3" && (run.bandLayout?.bands.more ?? 0)>0
            && grid.state.items.first{$0.id=="run"}!.parts.map(\.id)==["t0","t1","t2","t3","t4"])
        try shot(view,folder.appendingPathComponent("r10-bloque-corto-tarea-activa-\(name).png"))
        // Switching to the second task brings back the plain order.
        var state=view.state
        state.items[0].parts=parts(active:1)
        view.update(state)
        let again=grid.itemViews["run"]!.bandLayout?.bands.bands.map(\.part.id) ?? []
        try checks.check(name+" r10 rows: after switching to the second task the rows follow it [\(again)]",again.contains("t1") && !again.contains("t3"))
        window.close()
    }
}

/// 2. Double click and drag-to-create stop at a Google meeting (and at a foreign block and a finished block's session
/// end); ⇧ at the press or during the drag overlaps on purpose.
private func busySpanChecks(_ folder:URL,_ checks:Checks)throws{
    var foreign=PlannerItem(id:"other",kind:.block,title:"Bloque de Marta",start:at(19),end:at(20),editable:false)
    foreign.account="CutMax"
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=scenePlanner(dark:dark,items:[googleMeeting(17,18),foreign])
        view.scroll(toHour:15)
        let grid=view.grid
        let x=grid.geometry.columnX(0)+200
        func point(_ hour:Double)->NSPoint{NSPoint(x:x,y:grid.geometry.y(hour:hour))}
        // Double click a little above the meeting: the draft ends where the meeting starts.
        grid.mouseDown(with:press(.leftMouseDown,grid,point(16.85)));grid.mouseUp(with:press(.leftMouseUp,grid,point(16.85)))
        grid.mouseDown(with:press(.leftMouseDown,grid,point(16.85),clicks:2))
        try checks.check(name+" r10 busy: a double click just above a Google meeting drafts 16:45 – 17:00, stopping at it [\(String(describing:grid.draft))]",
            grid.draft?.start==at(16.75) && grid.draft?.end==at(17) && grid.draftBlock==nil)
        let rect=grid.draftRect(day:0,at(16.75),at(17)),meet=grid.itemViews["meet"]!.frame
        let hint=NSRect(x:grid.draftHint.frame.minX,y:grid.draftHint.frame.minY,width:grid.draftHint.frame.width-8,height:grid.draftHint.frame.height-8)
        try checks.check(name+" r10 busy: the short draft keeps its title inside it, takes the blocks' span, and its hint goes above so the meeting stays readable [\(rect) \(grid.draftField.frame) \(hint)]",
            rect.minX==meet.minX && rect.width==meet.width && rect.contains(grid.draftField.frame) && hint.maxY<=rect.minY && !hint.intersects(meet))
        try shot(view,folder.appendingPathComponent("r10-doble-clic-para-en-reunion-\(name).png"))
        grid.endDraft()
        // Before a foreign block too.
        grid.mouseDown(with:press(.leftMouseDown,grid,point(18.6)));grid.mouseUp(with:press(.leftMouseUp,grid,point(18.6)))
        grid.mouseDown(with:press(.leftMouseDown,grid,point(18.6),clicks:2))
        try checks.check(name+" r10 busy: a double click before someone else's block stops at it (18:30 – 19:00) [\(String(describing:grid.draft))]",
            grid.draft?.start==at(18.5) && grid.draft?.end==at(19))
        grid.endDraft()
        // ⇧ double click overlaps on purpose.
        grid.mouseDown(with:press(.leftMouseDown,grid,point(16.85),flags:.shift));grid.mouseUp(with:press(.leftMouseUp,grid,point(16.85),flags:.shift))
        grid.mouseDown(with:press(.leftMouseDown,grid,point(16.85),flags:.shift,clicks:2))
        try checks.check(name+" r10 busy: ⇧ double click keeps the whole hour over the meeting",grid.draft?.start==at(16.75) && grid.draft?.end==at(17.75))
        grid.endDraft()
        // Drag down across the meeting: cut at 17:00.
        grid.mouseDown(with:press(.leftMouseDown,grid,point(16)))
        grid.mouseDragged(with:press(.leftMouseDragged,grid,point(17.5)))
        var span:(start:Date,end:Date,block:PlannerPlacement?)?
        if case let .create(day,from,to)? = grid.gesture { span=grid.createSpan(day:day,from:from,to:to) }
        try checks.check(name+" r10 busy: dragging down into the meeting stops at its start [\(String(describing:span.map{($0.start,$0.end)}))]",
            span?.start==at(16) && span?.end==at(17))
        // ⇧ pressed during the drag: the overlap is deliberate.
        grid.mouseDragged(with:press(.leftMouseDragged,grid,point(17.75),flags:.shift))
        if case let .create(day,from,to)? = grid.gesture { span=grid.createSpan(day:day,from:from,to:to) }
        try checks.check(name+" r10 busy: ⇧ during the drag lets it run over the meeting (16:00 – 17:45)",span?.start==at(16) && span?.end==at(17.75))
        grid.mouseUp(with:press(.leftMouseUp,grid,point(17.75)))
        try checks.check(name+" r10 busy: letting go drafts the overlapping block",grid.draft?.start==at(16) && grid.draft?.end==at(17.75))
        grid.endDraft()
        // Drag up from after the meeting: it stops at the meeting's end.
        grid.mouseDown(with:press(.leftMouseDown,grid,point(18.75)))
        grid.mouseDragged(with:press(.leftMouseDragged,grid,point(16.5)))
        grid.mouseUp(with:press(.leftMouseUp,grid,point(16.5)))
        try checks.check(name+" r10 busy: dragging up from 18:45 stops at the meeting's end (18:00) [\(String(describing:grid.draft))]",
            grid.draft?.start==at(18) && grid.draft?.end==at(18.75))
        grid.endDraft()
        window.close()
    }
    // A finished block only until its session's end; an unplanned session never stops a new block.
    let session=PlannerItem(id:"s",kind:.session,title:"Llamada",start:at(15.25),end:at(15.75),realMinutes:30)
    let (view,window)=scenePlanner(items:[earlyBlock(),session,googleMeeting(16.5,17)])
    let grid=view.grid
    let a=grid.freeSpan(day:0,from:at(10),to:at(12.5)),b=grid.freeSpan(day:0,from:at(12.25),to:at(13.25)),c=grid.freeSpan(day:0,from:at(15),to:at(17))
    try checks.check("r10 busy: freeSpan stops at a finished block's start, runs through its freed hours, ignores a session and stops at a meeting [\(a) \(b) \(c)]",
        a.end==at(11) && b.start==at(12.25) && b.end==at(13.25) && c.start==at(15) && c.end==at(16.5))
    window.close()
}

/// 3. A finished block's worked part: one click and a double click open its card; a drag moves and resizes nothing;
/// its freed hours still create; ↻ stays as its own action.
private func workedPartChecks(_ checks:Checks)throws{
    let (view,window)=scenePlanner(items:[earlyBlock(),sceneBlock])
    view.scroll(toHour:10.5)
    let grid=view.grid
    var opened:[String]=[],changed:[String]=[],began=0
    grid.onOpen={opened.append($0)};grid.onChangeBlock={id,_,_ in changed.append(id)};grid.onGestureBegan={began+=1}
    let frame=grid.itemViews["past"]!.frame
    func point(_ hour:Double)->NSPoint{NSPoint(x:frame.midX,y:grid.geometry.y(hour:hour))}
    grid.mouseDown(with:press(.leftMouseDown,grid,point(11.4)));grid.mouseUp(with:press(.leftMouseUp,grid,point(11.4)))
    try checks.check("r10 worked: one click on the worked part opens the card",opened==["past"] && grid.draft==nil)
    grid.mouseDown(with:press(.leftMouseDown,grid,point(11.4),clicks:2))
    try checks.check("r10 worked: the second click of a double click starts no task draft",grid.draft==nil && grid.draftBlock==nil && grid.gesture==nil)
    grid.mouseUp(with:press(.leftMouseUp,grid,point(11.4),clicks:2))
    try checks.check("r10 worked: a double click opens the card [\(opened)]",opened==["past","past"] && grid.draft==nil)
    try checks.check("r10 worked: taskBlock never offers a finished block",grid.taskBlock(day:0,at:at(11.5))==nil)
    // Drag from the middle and from the top edge: nothing moves, nothing opens, no gesture begins.
    opened.removeAll()
    for start in [point(11.4),NSPoint(x:frame.midX,y:frame.minY+2)]{
        grid.mouseDown(with:press(.leftMouseDown,grid,start))
        grid.mouseDragged(with:press(.leftMouseDragged,grid,NSPoint(x:start.x,y:start.y+90)))
        grid.mouseUp(with:press(.leftMouseUp,grid,NSPoint(x:start.x,y:start.y+90)))
    }
    let past=grid.state.items.first{$0.id=="past"}!
    try checks.check("r10 worked: dragging the worked part or its top edge moves and resizes nothing [\(changed) \(opened) began \(began)]",
        changed.isEmpty && opened.isEmpty && began==0 && past.start==at(11) && past.end==at(12.75) && grid.draft==nil && grid.ghost==nil)
    try checks.check("r10 worked: no resize cursor on its top edge",grid.edge(at:NSPoint(x:frame.midX,y:frame.minY+2))==nil
        && grid.pointerCursor(at:NSPoint(x:frame.midX,y:frame.minY+2)) != .resizeUpDown)
    // The freed hours still draw a new block, and ↻ is still the explicit way back.
    grid.mouseDown(with:press(.leftMouseDown,grid,point(12.3)))
    grid.mouseDragged(with:press(.leftMouseDragged,grid,point(13.25)))
    grid.mouseUp(with:press(.leftMouseUp,grid,point(13.25)))
    try checks.check("r10 worked: its freed hours still draft a new block [\(String(describing:grid.draft))]",grid.draft?.start==at(12.25) && grid.draft?.end==at(13.25) && grid.draftBlock==nil)
    grid.endDraft()
    try checks.check("r10 worked: ↻ «Reanudar bloque» stays as its action",
        grid.itemViews["past"]!.accessibilityCustomActions()?.map(\.name)==[PlannerStartButton.resumeLabel])
    // A block not finished still moves (the rule is only for finished blocks).
    let focus=grid.itemViews["focus"]!.frame
    grid.mouseDown(with:press(.leftMouseDown,grid,NSPoint(x:focus.midX,y:focus.midY)))
    var moves=false;if case .move? = grid.gesture { moves=true }
    grid.mouseUp(with:press(.leftMouseUp,grid,NSPoint(x:focus.midX,y:focus.midY)))
    try checks.check("r10 worked: a block that is not finished still prepares a move",moves)
    window.close()
}

/// 4. VoiceOver: a finished block names its freed hours, a running block its active task.
private func voiceChecks(_ checks:Checks)throws{
    let past=PlannerText.accessibility(earlyBlock(),now:now,calendar:utc)
    try checks.check("r10 voice: a finished block with freed time says «Libre desde las 12:00» [\(past)]",
        past.contains("Terminado, Se puede reanudar, Libre desde las 12:00"))
    var whole=earlyBlock();whole.session=span(11,12.75)
    try checks.check("r10 voice: a finished block that used all its time says nothing about free time",
        !PlannerText.accessibility(whole,now:now,calendar:utc).contains("Libre desde"))
    let run=PlannerText.accessibility(shortRunning(),now:now,calendar:utc)
    try checks.check("r10 voice: a running block names its active task [\(run)]",
        run.hasPrefix("Bloque en curso, profundo, «Bloque corto», 13:00 a 14:00, Ahora: «Conectar pagos con Stripe»"))
    try checks.check("r10 voice: with no active task, or not running, no «Ahora»",
        !PlannerText.accessibility(shortRunning(active:nil),now:now,calendar:utc).contains("Ahora:")
        && !PlannerText.accessibility({var item=shortRunning();item.active=false;return item}(),now:now,calendar:utc).contains("Ahora:"))
    let (view,window)=scenePlanner(items:[earlyBlock(),shortRunning()])
    try checks.check("r10 voice: the boxes carry those labels",
        (view.grid.itemViews["past"]!.accessibilityLabel() ?? "").contains("Libre desde las 12:00")
        && (view.grid.itemViews["run"]!.accessibilityLabel() ?? "").contains("Ahora: «Conectar pagos con Stripe»"))
    window.close()
}

/// 5. Lanes by `occupiedEnd`: a block made in a finished block's freed hours keeps the column's width, and the finished
/// block's outline stops where it starts. Final state, nothing being dragged.
private func freedLaneChecks(_ folder:URL,_ checks:Checks)throws{
    let fresh=PlannerItem(id:"new",kind:.block,title:"Preparar la demo",start:at(12.25),end:at(13.25),depth:.deep,editable:true,source:"Todoist")
    let lanes=PlannerGeometry.lanes([("past",at(11),earlyBlock().occupiedEnd),("new",at(12.25),at(13.25))])
    try checks.check("r10 lanes: by occupiedEnd the finished block and the new one share no cluster",lanes["past"]?.count==1 && lanes["new"]?.count==1)
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=scenePlanner(dark:dark,items:[earlyBlock(),fresh])
        view.scroll(toHour:10.5)
        let grid=view.grid
        let past=grid.placements.first{$0.item.id=="past"}!,new=grid.placements.first{$0.item.id=="new"}!
        try checks.check(name+" r10 lanes: the new block keeps the whole width, not a column beside the finished one [\(past.frame) \(new.frame)]",
            past.lanes==1 && new.lanes==1 && new.frame.minX==past.frame.minX && new.frame.width==past.frame.width)
        try checks.check(name+" r10 lanes: the finished block's outline stops where the new block starts, its worked fill kept",
            past.frame.maxY<=new.frame.minY && past.frame.maxY>=grid.geometry.y(hour:12) && !past.fills.isEmpty
            && grid.placement(at:NSPoint(x:new.frame.midX,y:new.frame.minY+4))?.item.id=="new" && grid.gesture==nil && grid.draft==nil)
        try shot(view,folder.appendingPathComponent("r10-terminado-y-bloque-nuevo-en-hueco-\(name).png"))
        window.close()
    }
    // Something else in the column at the worked hours still takes its own lane.
    let (view,window)=scenePlanner(items:[earlyBlock(),googleMeeting(11.5,12.5)])
    let grid=view.grid
    try checks.check("r10 lanes: a meeting during the worked hours still sits beside the finished block",
        grid.placements.first{$0.item.id=="past"}!.lanes==2 && grid.placements.first{$0.item.id=="meet"}!.lanes==2)
    window.close()
}

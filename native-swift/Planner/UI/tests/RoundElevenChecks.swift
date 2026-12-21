import AppKit
@testable import PlannerUI

/// Round 11 of the audit: a 15–30 min running block (the one-line box) names its active task when its list does not
/// fit («Título · Ahora: tarea +N», shorter forms when narrow); ⌥↓ on a new block's draft stops at the next busy start
/// like a double click and a drag (⇧⌥↓ overlaps on purpose); a finished block draws no resize grip; VoiceOver says
/// «Ahora: «título»» even when the active task is the block's own title.
func roundElevenChecks(_ root:URL,_ checks:Checks)throws{
    let folder=root.appendingPathComponent("ronda11",isDirectory:true)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    try compactLineChecks(folder,checks)
    try keyboardSpanChecks(checks)
    try finishedGripChecks(folder,checks)
    try ownTitleVoiceChecks(checks)
}

private let tasks=["Revisar la PR de pagos","Responder a Marta","Práctica 4 · Bases de datos","Conectar pagos con Stripe","Preparar la demo"]
private func parts(active:Int?)->[PlannerBlockPart]{
    tasks.enumerated().map{PlannerBlockPart(id:"t\($0.offset)",title:$0.element,done:$0.offset==0,active:$0.offset==active)}
}
/// Running now (13:30), as the organizer composes it: the rows and the second line with every task.
private func running(_ a:Double,_ b:Double,active:Int?=3,id:String="run",title:String="Bloque corto")->PlannerItem{
    var item=PlannerItem(id:id,kind:.block,title:title,start:at(a),end:at(b),depth:.deep,editable:true)
    item.active=true;item.session=a<13.5 ? span(a,13.5):nil;item.parts=parts(active:active)
    item.subtitle=item.parts.map(\.title).joined(separator:PlannerText.separator);return item
}
/// Finished at 12:00 (session 11:00 – 12:00) though planned until 12:45.
private func earlyBlock()->PlannerItem{
    var item=PlannerItem(id:"past",kind:.block,title:"Correo y avisos",start:at(11),end:at(12.75),depth:.shallow,editable:true)
    item.finished=true;item.resumable=true;item.session=span(11,12);item.realMinutes=60;return item
}
private func meeting(_ a:Double,_ b:Double)->PlannerItem{
    PlannerItem(id:"meet",kind:.event,title:"Reunión con Marta",start:at(a),end:at(b),editable:false,account:"CutMax")
}
private func planner(_ mode:PlannerMode,dark:Bool=false,items:[PlannerItem])->(PlannerView,NSWindow){
    let view=PlannerView(state:PlannerState(mode:mode,anchor:at(0),now:now,items:items,calendar:utc))
    view.showsToolbar=false;view.showsLegend=false
    view.frame=NSRect(x:0,y:0,width:1110,height:640)
    let window=host(view,dark:dark);view.scroll(toHour:12)
    return (view,window)
}
private func shot(_ view:NSView,_ url:URL)throws{
    view.layoutSubtreeIfNeeded()
    let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:rep)
    try rep.representation(using:.png,properties:[:])!.write(to:url)
}
private func drawn(_ view:NSView){
    let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!;view.cacheDisplay(in:view.bounds,to:rep)
}
private func press(_ type:NSEvent.EventType,_ view:NSView,_ point:NSPoint,clicks:Int=1)->NSEvent{
    NSEvent.mouseEvent(with:type,location:view.convert(point,to:nil),modifierFlags:[],timestamp:0,windowNumber:view.window!.windowNumber,
        context:nil,eventNumber:0,clickCount:clicks,pressure:type == .leftMouseUp ? 0:1)!
}

/// 1. The one-line box of a short running block: the active task named, the rest as «+N».
private func compactLineChecks(_ folder:URL,_ checks:Checks)throws{
    let item=running(13.25,13.75)
    let wide=PlannerText.compactActive(item,width:400),mid=PlannerText.compactActive(item,width:110),narrow=PlannerText.compactActive(item,width:60)
    try checks.check("r11 compact: with room, «Título · Ahora: tarea +4» [\(wide?.text ?? "nil")]",
        wide?.title=="Bloque corto" && wide?.prefix=="Ahora: " && wide?.task=="Conectar pagos con Stripe" && wide?.more=="+4"
        && wide?.text=="Bloque corto · Ahora: Conectar pagos con Stripe +4")
    try checks.check("r11 compact: narrower, the block's title gives way to «Ahora: tarea +4» [\(mid?.text ?? "nil")]",
        mid?.title==nil && mid?.prefix=="Ahora: " && (mid?.task.hasPrefix("Con") ?? false) && mid?.more=="+4")
    try checks.check("r11 compact: very narrow, the task's title and «+4» [\(narrow?.text ?? "nil")]",
        narrow?.title==nil && narrow?.prefix=="" && (narrow?.task.hasPrefix("Con") ?? false) && narrow?.more=="+4")
    try checks.check("r11 compact: no active task, or the block not running: no active line",
        PlannerText.compactActive(running(13.25,13.75,active:nil),width:400)==nil
        && PlannerText.compactActive({var value=item;value.active=false;return value}(),width:400)==nil)
    var own=running(13.25,13.75,active:nil,title:"Conectar pagos con Stripe");own.titleTaskActive=true
    let ownLine=PlannerText.compactActive(own,width:400)
    try checks.check("r11 compact: the title itself is the active task: «Ahora: título +5», never the title twice [\(ownLine?.text ?? "nil")]",
        ownLine?.title==nil && ownLine?.prefix=="Ahora: " && ownLine?.task=="Conectar pagos con Stripe" && ownLine?.more=="+5")
    for (name,dark) in [("light",false),("dark",true)]{
        // Three days: a column too narrow for the whole list on one line.
        let (view,window)=planner(.threeDays,dark:dark,items:[running(13.25,13.75),running(13.75,14,id:"quarter",title:"Repaso")])
        let grid=view.grid
        let half=grid.itemViews["run"]!,quarter=grid.itemViews["quarter"]!
        drawn(grid)
        let line=half.compactShown
        try checks.check(name+" r11 compact: the 30-min running block is a one-line box and names its active task [\(Int(half.frame.height)) pt, \(line?.text ?? "nil")]",
            half.placement.short && line?.task=="Conectar pagos con Stripe" && line?.prefix=="Ahora: " && line?.more=="+4"
            && line?.title != nil && grid.state.items.first{$0.id=="run"}!.parts.map(\.id)==["t0","t1","t2","t3","t4"])
        try checks.check(name+" r11 compact: the 15-min running block names it too [\(Int(quarter.frame.height)) pt, \(quarter.compactShown?.text ?? "nil")]",
            quarter.placement.short && (quarter.compactShown?.task.hasPrefix("Con") ?? false) && quarter.compactShown?.more=="+4")
        try checks.check(name+" r11 compact: the line keeps clear of ▶/■ and inside the box",
            half.textGuards.allSatisfy{$0.maxX<=(half.play.map{$0.frame.minX+6} ?? half.bounds.maxX) && $0.minX>=0})
        try shot(view,folder.appendingPathComponent("r11-bloque-30-min-tarea-activa-\(name).png"))
        // Switching task: the line follows it.
        var state=view.state;state.items[0].parts=parts(active:2);view.update(state);drawn(grid)
        try checks.check(name+" r11 compact: after switching to the third task the line names it [\(grid.itemViews["run"]!.compactShown?.text ?? "nil")]",
            grid.itemViews["run"]!.compactShown?.task.hasPrefix("Práctica 4") ?? false)
        window.close()
    }
    // A list that fits on the line keeps the plain «Título · tareas» line; a block with no active task too.
    var fits=running(13.25,13.75);fits.parts=Array(parts(active:1).prefix(2));fits.subtitle="Revisar la PR · Marta"
    var idle=running(14.25,14.5,active:nil,id:"idle");idle.active=false;idle.session=nil
    let (view,window)=planner(.day,items:[fits,idle])
    drawn(view.grid)
    try checks.check("r11 compact: a list that fits, or a block not running, keeps its plain one-line box",
        view.grid.itemViews["run"]!.placement.short && view.grid.itemViews["run"]!.compactShown==nil && view.grid.itemViews["idle"]!.compactShown==nil)
    window.close()
}

/// 2. ⌥↓ on a new block's draft stops at the next busy start; ⇧⌥↓ runs over it on purpose.
private func keyboardSpanChecks(_ checks:Checks)throws{
    let session=PlannerItem(id:"s",kind:.session,title:"Llamada",start:at(15.25),end:at(15.75),realMinutes:30)
    let (view,window)=planner(.day,items:[meeting(17,18),earlyBlock(),session])
    let grid=view.grid
    func down(_ shift:Bool=false)->Bool{view.handleKey(key(125,flags:shift ? [.option,.shift]:.option,window:window))}
    func up()->Bool{view.handleKey(key(126,flags:.option,window:window))}
    view.beginQuickDraft(start:at(16),end:at(16.5))
    let a=down(),b=down(),c=down()
    try checks.check("r11 ⌥↓: the draft grows to the meeting's start and stops there (16:00 – 17:00) [\(String(describing:grid.draft))]",
        a && b && c && grid.draft?.end==at(17))
    try checks.check("r11 ⌥↓: ⇧⌥↓ runs over the meeting on purpose (17:15)",down(true) && grid.draft?.end==at(17.25))
    try checks.check("r11 ⌥↓: past the limit, ⌥↓ alone no longer grows it; ⌥↑ still shrinks it",
        down() && grid.draft?.end==at(17.25) && up() && grid.draft?.end==at(17) && down() && grid.draft?.end==at(17))
    grid.endDraft()
    // A finished block: its start stops a draft before it; its freed hours (after the session's end) do not.
    view.beginQuickDraft(start:at(10),end:at(10.5))
    _=down();_=down();_=down()
    try checks.check("r11 ⌥↓: a draft before a finished block stops at its start (11:00) [\(String(describing:grid.draft))]",grid.draft?.end==at(11))
    grid.endDraft()
    view.beginQuickDraft(start:at(12),end:at(12.5))
    _=down();_=down()
    try checks.check("r11 ⌥↓: in a finished block's freed hours it runs past its planned end (12:00 – 13:00) [\(String(describing:grid.draft))]",grid.draft?.end==at(13))
    grid.endDraft()
    // An unplanned session never stops a new block.
    view.beginQuickDraft(start:at(14.75),end:at(15.25))
    _=down();_=down()
    try checks.check("r11 ⌥↓: an unplanned session does not stop it (14:45 – 15:45) [\(String(describing:grid.draft))]",grid.draft?.end==at(15.75))
    grid.endDraft()
    window.close()
}

/// 3. A finished block draws no resize grip and gives no resize cursor; an open block keeps both.
private func finishedGripChecks(_ folder:URL,_ checks:Checks)throws{
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=planner(.day,dark:dark,items:[earlyBlock(),sceneBlock])
        view.scroll(toHour:10.5)
        let grid=view.grid
        let past=grid.itemViews["past"]!,frame=past.frame
        grid.mouseDown(with:press(.leftMouseDown,grid,NSPoint(x:frame.midX,y:frame.midY)))
        grid.mouseUp(with:press(.leftMouseUp,grid,NSPoint(x:frame.midX,y:frame.midY)))
        try checks.check(name+" r11 grip: a click selects the finished block but it draws no grip",
            grid.selectedID=="past" && past.grip && !past.showsGrip)
        try checks.check(name+" r11 grip: no resize cursor on its bottom edge",
            [frame.maxY-3,frame.maxY-1].allSatisfy{grid.pointerCursor(at:NSPoint(x:frame.midX,y:$0)) != .resizeUpDown && grid.edge(at:NSPoint(x:frame.midX,y:$0))==nil})
        try shot(view,folder.appendingPathComponent("r11-terminado-sin-asa-\(name).png"))
        grid.select("focus")
        let open=grid.itemViews["focus"]!
        try checks.check(name+" r11 grip: a block that is not finished keeps its grip and its resize edge",
            open.showsGrip && grid.edge(at:NSPoint(x:open.frame.midX,y:open.frame.maxY-3))==false)
        window.close()
    }
}

/// 4. VoiceOver says «Ahora: «título»» even when the active task is the block's own title.
private func ownTitleVoiceChecks(_ checks:Checks)throws{
    let title="Conectar pagos con Stripe"
    var same=running(13,14,title:title)
    let label=PlannerText.accessibility(same,now:now,calendar:utc)
    try checks.check("r11 voice: an active part titled like the block still says «Ahora» [\(label)]",
        label.hasPrefix("Bloque en curso, profundo, «\(title)», 13:00 a 14:00, Ahora: «\(title)»"))
    var own=running(13,14,active:nil,title:title);own.titleTaskActive=true
    var alone=own;alone.parts=[];alone.subtitle=nil
    try checks.check("r11 voice: the block's own task in focus (kept out of its rows) says «Ahora: «título»», with or without other rows",
        PlannerText.accessibility(own,now:now,calendar:utc).contains("13:00 a 14:00, Ahora: «\(title)»")
        && PlannerText.accessibility(alone,now:now,calendar:utc).contains("13:00 a 14:00, Ahora: «\(title)»"))
    var paused=own;paused.active=false
    same.parts[3].active=false;same.parts[2].active=true;same.titleTaskActive=true
    try checks.check("r11 voice: not running, no «Ahora»; an active row wins over the title",
        !PlannerText.accessibility(paused,now:now,calendar:utc).contains("Ahora:")
        && PlannerText.accessibility(same,now:now,calendar:utc).contains("Ahora: «Práctica 4 · Bases de datos»"))
    let (view,window)=planner(.day,items:[own])
    try checks.check("r11 voice: the box carries it",(view.grid.itemViews["run"]!.accessibilityLabel() ?? "").contains("Ahora: «\(title)»"))
    window.close()
}

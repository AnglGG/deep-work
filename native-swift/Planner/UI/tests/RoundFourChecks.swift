import AppKit
@testable import PlannerUI

/// Round 4 of the audit: a scroll by hand is never pulled back to the focused row (only a focus move brings its row into
/// view), the card's header title is capped to two lines and the card never outgrows its room, a drop near the now line
/// goes to the nearer of the line and the quarter (ties to the quarter), and every row of «Tareas del bloque» offers
/// «Abrir tarea» (menu, ⌘O/⌘↩, VoiceOver) with origin · project under rows that share a title.
func roundFourChecks(_ root:URL,_ checks:Checks)throws{
    try manualScrollChecks(root,checks)
    try titleCapChecks(root,checks)
    try nearestDropChecks(root,checks)
    try openTaskChecks(root,checks)
}

private let titles=["Conectar pagos con Stripe","Revisar PR de marketing-hub","Práctica 4 · Bases de datos","Llamar al seguro","Preparar la demo",
    "Escribir el changelog","Actualizar dependencias","Responder a Marta","Leer el paper de atención","Corregir el onboarding",
    "Exportar métricas","Cerrar la semana"]
private func blockDetail(title:String="Bloque de foco de la tarde",editable:Bool=true,tasks:[PlannerBlockTask]?=nil)->PlannerBlockDetail{
    var detail=PlannerBlockDetail(id:"focus",title:title,when:"Lunes, 9 de noviembre · 15:00 – 17:00",color:Theme.deep,
        calendar:"Google · Personal",editable:editable)
    detail.blockTasks=tasks ?? titles.enumerated().map{PlannerBlockTask(id:"t\($0)",title:$1,outcome:$0<2 ? .complete:nil,active:$0==3)}
    return detail
}
private let block=PlannerItem(id:"focus",kind:.block,title:"Bloque de foco de la tarde",start:at(15),end:at(17),depth:.deep,editable:true)
private func open(_ detail:@escaping ()->PlannerBlockDetail,height:CGFloat=560,dark:Bool=false)->(PlannerView,NSWindow){
    let view=PlannerView(state:state(.day,items:[block]));view.frame=NSRect(x:0,y:0,width:1110,height:height)
    let window=host(view,dark:dark);view.scroll(toHour:14)
    view.detail={ $0=="focus" ? detail():nil }
    view.showDetail("focus")
    return (view,window)
}
private func spin(_ seconds:TimeInterval){RunLoop.current.run(until:Date().addingTimeInterval(seconds))}

/// Row 1 has the focus; a trackpad scroll (live, then ended) and a wheel scroll (settled a moment later) both end near
/// row 12 and stay there, on a whole row, with row 1 still focused and out of sight. A check pressed with the pointer on
/// row 12 keeps the list there. Moving the focus (row 2, then row 11) brings each row into view.
private func manualScrollChecks(_ root:URL,_ checks:Checks)throws{
    var detail=blockDetail()
    let (view,window)=open({detail})
    let card=view.card!,clip=card.scroll.contentView
    view.onBlockTaskOutcome={block,task,outcome in
        if let index=detail.blockTasks.firstIndex(where:{$0.id==task}){detail.blockTasks[index].outcome=outcome == .complete ? .complete:nil}
        view.showDetail(block)
    }
    window.makeFirstResponder(card.checks[0])
    try checks.check("manual scroll: the card scrolls, row 1 focused at the top",card.scrolls && clip.bounds.minY<0.5 && card.focusedTask=="t0")
    func onStop()->Bool{card.scrollStops.contains{abs($0-clip.bounds.minY)<0.5}}
    func shows(_ index:Int)->Bool{clip.bounds.contains(card.checks[index].frame)}
    let most=card.body.frame.height-clip.bounds.height
    // A trackpad scroll: live, ending 3 pt short of the end (between two rows).
    NotificationCenter.default.post(name:NSScrollView.willStartLiveScrollNotification,object:card.scroll)
    clip.scroll(to:NSPoint(x:0,y:most-3));card.scroll.reflectScrolledClipView(clip)
    NotificationCenter.default.post(name:NSScrollView.didEndLiveScrollNotification,object:card.scroll)
    try checks.check("manual scroll: a trackpad scroll to row 12 stays there, on a whole row, row 1 still focused and out of sight",
        clip.bounds.minY>most-PlannerBlockCard.taskRow-0.5 && onStop() && shows(11) && !clip.bounds.intersects(card.checks[0].frame)
        && window.firstResponder===card.checks[0] && card.focusedTask=="t0")
    try snapshot(view,root.appendingPathComponent("r4-manual-scroll-row12-focus-row1.png"))
    // A wheel scroll (no live phase): it settles a moment later on the nearest row, not back on row 1.
    let stops=card.scrollStops,between=stops[stops.count/2]+9
    clip.scroll(to:NSPoint(x:0,y:between));card.scroll.reflectScrolledClipView(clip)
    // The settle runs 0.15 s after the last scroll: wait for it (at most 2 s), then look where the list rests.
    let deadline=Date().addingTimeInterval(2)
    while !onStop() && Date()<deadline{spin(0.05)}
    try checks.check("manual scroll: a wheel scroll settles on the nearest row a moment later, not back on the focused row [\(between) → \(clip.bounds.minY), stop \(onStop())]",
        onStop() && abs(clip.bounds.minY-between)<PlannerBlockCard.taskRow && clip.bounds.minY>20 && !shows(0) && window.firstResponder===card.checks[0])
    // A check pressed with the pointer on row 12 (the focus stays on row 1): the card updates in place, the list stays.
    clip.scroll(to:NSPoint(x:0,y:stops.last!));card.scroll.reflectScrolledClipView(clip)
    let end=clip.bounds.minY
    card.checks[11].performClick(nil)
    try checks.check("manual scroll: a check pressed on row 12 keeps the list at row 12, row 1 keeps the focus",view.card===card
        && abs(clip.bounds.minY-end)<0.5 && card.listTasks[11].done && window.firstResponder===card.checks[0])
    // A focus move brings its row into view, on a whole row.
    window.makeFirstResponder(card.checks[1])
    try checks.check("manual scroll: moving the focus to row 2 brings it into view",clip.bounds.contains(card.checks[1].frame.insetBy(dx:0,dy:-3)) && onStop())
    window.makeFirstResponder(card.checks[10])
    try checks.check("manual scroll: moving the focus to row 11 brings it into view",clip.bounds.contains(card.checks[10].frame.insetBy(dx:0,dy:-3)) && onStop())
    try checks.check("manual scroll hidden",!window.isVisible && !NSApp.isActive)
    window.close()
}

/// A title of four lines in a short window: two lines in the header, the second ending in «…», the whole title in the
/// tooltip and the VoiceOver label; the card fits the planner's room, also when that room is smaller than header + a row.
private func titleCapChecks(_ root:URL,_ checks:Checks)throws{
    let long="Preparar la entrega final del trabajo de fin de grado con todos los anexos, la bibliografía revisada, las figuras en alta resolución y la presentación para el tribunal"
    for (name,dark) in [("light",false),("dark",true)]{
        let detail=blockDetail(title:long)
        // Short, yet tall enough for two lines and a whole row under them (round 5 takes a shorter one to one line).
        let (view,window)=open({detail},height:420,dark:dark)
        let card=view.card!,room=view.cardRoom
        try checks.check(name+" title cap: two lines, the second ends in «…»",card.titleLines.count==2 && card.titleLines[1].hasSuffix("…")
            && card.titleTruncated && card.titleLines.allSatisfy{PlannerText.width($0,PlannerBlockCard.titleFont)<=card.textWidth+0.5})
        try checks.check(name+" title cap: the whole title in the tooltip and for VoiceOver",card.toolTip==long && card.accessibilityLabel()==long)
        try checks.check(name+" title cap: the header holds two lines and the time",
            abs(card.headerHeight-(PlannerBlockCard.headHeight+12+2*22.5+3+16+7))<0.01)
        try checks.check(name+" title cap: the card fits the room of a short window \(card.frame) in \(room)",card.frame.height<=room.height+0.5
            && card.frame.minY>=room.minY-0.5 && card.frame.maxY<=room.maxY+0.5 && card.scroll.frame.height>0 && card.scrolls)
        try snapshot(view,root.appendingPathComponent("r4-title-two-lines-short-window-\(name).png"))
        let tight=card.headerHeight+40
        card.maxHeight=tight
        try checks.check(name+" title cap: a room smaller than header + a row is still respected",abs(card.frame.height-tight)<0.5
            && card.scroll.frame.height>=0 && card.scroll.frame.maxY<=card.frame.height)
        window.close()
    }
    let short=blockDetail(title:"Bloque corto")
    let (view,window)=open({short},height:330)
    try checks.check("title cap: a short title keeps one line and no tooltip",view.card!.titleLines.count==1 && !view.card!.titleTruncated && view.card!.toolTip==nil)
    window.close()
}

/// With the now line at 14:13, a drop at 14:12 or 14:13 is now (14:13) and at 14:14 (as near to both) or 14:15 is
/// 14:15, in the preview and the drop alike; tomorrow's column keeps the quarter.
private func nearestDropChecks(_ root:URL,_ checks:Checks)throws{
    let minute=at(14+13/60.0)
    let view=PlannerView(state:PlannerState(mode:.threeDays,anchor:at(0),now:minute,items:[],calendar:utc));view.frame=NSRect(x:0,y:0,width:960,height:600)
    let window=host(view);view.scroll(toHour:13)
    let grid=view.grid
    var previews:[Date]=[],dropped:[Date]=[]
    view.previewDrop={_,start,_ in previews.append(start);return PlannerDropPreview(start:start,end:start.addingTimeInterval(3600),action:start==minute ? "Empezar ahora":"Planificar")}
    view.onDropTask={_,start in dropped.append(start)}
    let pasteboard=NSPasteboard(name:NSPasteboard.Name("planner-nearest-drop-\(ProcessInfo.processInfo.processIdentifier)"))
    pasteboard.clearContents();pasteboard.writeObjects([PlannerPasteboard.item(taskID:"todoist:7")])
    func point(_ y:CGFloat,day:Int=0)->NSPoint{NSPoint(x:grid.geometry.columnX(day)+grid.geometry.columnWidth*0.6,y:y)}
    for (m,expected,label) in [(12,minute,"now"),(13,minute,"now"),(14,at(14.25),"14:15 (tie)"),(15,at(14.25),"14:15")]{
        let y=grid.geometry.y(hour:14+Double(m)/60)
        grid.showDrop(at:point(y),taskID:"todoist:7")
        let preview=grid.dropTime==expected && previews.last==expected
        if m==12 || m==15 {try snapshot(view,root.appendingPathComponent("r4-drop-14\(m)-now-1413.png"))}
        try checks.check("nearest drop: 14:\(m) with the line at 14:13 is \(label) in the preview and the drop",preview
            && grid.geometry.dropTime(at:point(y))?.date==expected && grid.acceptDrop(pasteboard,at:point(y)) && dropped.last==expected)
    }
    try checks.check("nearest drop: the preview says «Empezar ahora» only for now",{
        grid.showDrop(at:point(grid.geometry.y(hour:14+12/60.0)),taskID:"todoist:7");let a=grid.dropPreview?.action
        grid.showDrop(at:point(grid.geometry.y(hour:14.25)),taskID:"todoist:7");let b=grid.dropPreview?.action
        return a=="Empezar ahora" && b=="Planificar"}())
    try checks.check("nearest drop: tomorrow's column keeps the quarter",grid.geometry.dropTime(at:point(grid.geometry.y(hour:14+13/60.0),day:1))?.date==at(14.25,day:1))
    pasteboard.releaseGlobally()
    window.close()
}

/// Two rows titled «Preparar la demo» (and a done one written «preparar la demo ») show origin · project under their
/// titles; a unique title shows none. Every row offers «Abrir tarea»: its context menu (also over «ahora»), ⌘O and ⌘↩
/// on the focused row and a VoiceOver action, with block and task ids; read-only blocks offer it too, without «Sacar».
private func openTaskChecks(_ root:URL,_ checks:Checks)throws{
    func tasks()->[PlannerBlockTask]{[
        PlannerBlockTask(id:"a",title:"Preparar la demo",subtitle:"Todoist · CutMax"),
        PlannerBlockTask(id:"b",title:"Preparar la demo",subtitle:"Notion · Budgy",active:true),
        PlannerBlockTask(id:"c",title:"Llamar al seguro",subtitle:"Recordatorios · Personal")]}
    func make(editable:Bool)->PlannerBlockDetail{
        var detail=blockDetail(editable:editable,tasks:tasks())
        detail.doneTasks=[PlannerBlockDetail.Task(id:"d",title:"preparar la demo ",subtitle:"Todoist · Universidad",logo:nil)]
        return detail
    }
    for (name,dark) in [("light",false),("dark",true)]{
        let detail=make(editable:true)
        let (view,window)=open({detail},dark:dark)
        var opened:[String]=[],removed:[String]=[]
        view.onBlockTaskOpen={opened.append("\($0):\($1)")};view.onBlockTaskRemove={removed.append("\($0):\($1)")}
        let card=view.card!
        try checks.check(name+" open: rows sharing a title show origin · project, a unique one does not",
            card.listTasks.map(\.subtitle)==["Todoist · CutMax","Notion · Budgy",nil,"Todoist · Universidad"])
        try checks.check(name+" open: a row with its subtitle is taller, its check covers both lines, the «×» stays by the title",
            abs(card.checks[0].frame.height-(PlannerBlockCard.taskRow+PlannerBlockCard.subtitleLine-4))<0.01 && abs(card.checks[2].frame.height-24)<0.01
            && card.checks[1].frame.minY>=card.checks[0].frame.maxY && abs(card.removes[1].frame.minY-card.checks[1].frame.minY)<0.01
            && card.checks[0].boxTop==4.5 && card.checks[2].boxTop==nil)
        try checks.check(name+" open: the pointer over a subtitle is that row",
            card.taskID(at:NSPoint(x:PlannerBlockCard.textX+30,y:card.checks[1].frame.maxY-3))=="b"
            && card.taskID(at:NSPoint(x:PlannerBlockCard.textX+30,y:card.checks[2].frame.midY))=="c")
        try checks.check(name+" open: VoiceOver hears the subtitle with the title",card.checks[1].accessibilityLabel()=="«Preparar la demo», Notion · Budgy, Tarea activa"
            && card.checks[2].accessibilityLabel()=="«Llamar al seguro»")
        // The context menu: on the row, over «ahora» (no control there) and on the «×».
        let menu=card.checks[1].menu(for:mouse(.rightMouseDown,card.checks[1],NSPoint(x:40,y:10)))
        try checks.check(name+" open: the row's context menu offers «Abrir tarea» (⌘O) and «Sacar del bloque»",
            menu?.items.map(\.title)==["Abrir tarea","Sacar del bloque"] && menu?.items.first?.keyEquivalent=="o"
            && menu?.items.first?.keyEquivalentModifierMask == .command)
        menu?.performActionForItem(at:0)
        try checks.check(name+" open: «Abrir tarea» in the menu sends block and task",opened==["focus:b"])
        let nowPoint=NSPoint(x:PlannerBlockCard.width-20-card.removeRoom-10,y:card.checks[1].frame.minY+12)
        let bodyMenu=card.body.menu(for:mouse(.rightMouseDown,card.body,nowPoint))
        bodyMenu?.performActionForItem(at:0)
        try checks.check(name+" open: a secondary click over «ahora» opens the same row's menu",bodyMenu != nil && opened.last=="focus:b")
        card.removes[2].menu?.performActionForItem(at:1)
        try checks.check(name+" open: the «×» carries the menu too",removed==["focus:c"])
        // Keyboard: ⌘O and ⌘↩ on the focused row (through the planner and as a key equivalent on the row itself).
        window.makeFirstResponder(card.checks[0])
        try checks.check(name+" open: ⌘O on the focused row opens it",view.handleKey(key(31,chars:"o",flags:.command,window:window)) && opened.last=="focus:a")
        window.makeFirstResponder(card.checks[2])
        try checks.check(name+" open: ⌘↩ on the focused row opens it",view.handleKey(key(36,chars:"\r",flags:.command,window:window)) && opened.last=="focus:c")
        try checks.check(name+" open: the row takes ⌘O as a key equivalent before any menu",
            card.checks[2].performKeyEquivalent(with:key(31,chars:"o",flags:.command,window:window)) && opened.count==5 && opened.last=="focus:c"
            && !card.checks[0].performKeyEquivalent(with:key(31,chars:"o",flags:.command,window:window)) && opened.count==5)
        try checks.check(name+" open: «o» without ⌘ is left alone",!view.handleKey(key(31,chars:"o",window:window)) && opened.count==5)
        let action=card.checks[3].accessibilityCustomActions()?.first{$0.name=="Abrir tarea"}
        _ = action?.handler?()
        try checks.check(name+" open: each row offers «Abrir tarea» to VoiceOver, first",action != nil && opened.last=="focus:d"
            && card.checks[3].accessibilityCustomActions()?.map(\.name)==["Abrir tarea","Sacar del bloque"])
        try checks.check(name+" open: the tooltip tells the shortcut",card.checks[0].toolTip?.hasSuffix("⌘O: Abrir tarea")==true)
        window.makeFirstResponder(card.checks[1])
        try snapshot(view,root.appendingPathComponent("r4-same-title-subtitles-\(name).png"))
        window.close()
    }
    // Read-only: «Abrir tarea» stays, «Sacar del bloque» does not.
    let locked=make(editable:false)
    let (view,window)=open({locked})
    var opened:[String]=[];view.onBlockTaskOpen={opened.append("\($0):\($1)")}
    let card=view.card!
    let menu=card.checks[0].menu
    window.makeFirstResponder(card.checks[1])
    try checks.check("open: a read-only block still opens its tasks (menu, ⌘O, VoiceOver), without «Sacar del bloque»",
        menu?.items.map(\.title)==["Abrir tarea"] && card.checks[0].accessibilityCustomActions()?.map(\.name)==["Abrir tarea"]
        && view.handleKey(key(31,chars:"o",flags:.command,window:window)) && opened==["focus:b"])
    window.close()
}

import AppKit
@testable import PlannerUI

/// Round 9 of the audit: a finished block's freed hours take a press and drag as free time (a new block, never a move or
/// resize of the finished block); `PlannerItem.freedFrom` / `occupiedEnd` are the one public rule; in the card only the
/// box completes (a second click on a title just switched to never writes «hecha»), the active row is said («Tarea
/// activa») and a switch is announced once; `PlannerBlockDetail.switchTitle` names the switch («Reanudar y cambiar» while
/// paused); the focused row's hint is compact so the title stays whole; shortcuts follow the menu's rule.
func roundNineChecks(_ root:URL,_ checks:Checks)throws{
    let folder=root.appendingPathComponent("ronda9",isDirectory:true)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    try freedDragChecks(folder,checks)
    try freedDropPreviewChecks(folder,checks)
    try boxOnlyChecks(folder,checks)
    try switchTitleChecks(checks)
    try shortcutRuleChecks(checks)
}

/// Finished at 12:00 (session 11:00 – 12:00) though planned until 12:45; the running block starts at 13:00.
private func earlyBlock(sessionEnd:Double=12)->PlannerItem{
    var item=PlannerItem(id:"past",kind:.block,title:"Correo y avisos",start:at(11),end:at(12.75),depth:.shallow,editable:true)
    item.finished=true;item.resumable=true;item.session=span(11,sessionEnd);item.realMinutes=Int((sessionEnd-11)*60);return item
}
private func liveBlock()->PlannerItem{
    var item=PlannerItem(id:"run",kind:.block,title:"Bloque de la mañana",start:at(13),end:at(15),depth:.deep,editable:true)
    item.active=true;item.session=span(13,13.5);return item
}
private func shot(_ view:NSView,_ url:URL)throws{
    view.layoutSubtreeIfNeeded()
    let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:rep)
    try rep.representation(using:.png,properties:[:])!.write(to:url)
}

/// Press and drag on the freed hours: `.create`, clipped at the next block (13:00); the finished block keeps its hours.
/// A plain click on its worked part or on the freed hours opens its card; the worked part never moves (round 10).
private func freedDragChecks(_ folder:URL,_ checks:Checks)throws{
    let pub=earlyBlock()
    try checks.check("r9 api: freedFrom and occupiedEnd mark the finished block's freed hours (12:00), nil / end otherwise",
        pub.freedFrom==at(12) && pub.occupiedEnd==at(12) && liveBlock().freedFrom==nil && liveBlock().occupiedEnd==at(15)
        && sceneBlock.freedFrom==nil && sceneBlock.occupiedEnd==sceneBlock.end)
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=scenePlanner(dark:dark,items:[earlyBlock(),liveBlock()])
        view.scroll(toHour:10.5)
        let grid=view.grid
        var opened:[String]=[],changed:[String]=[]
        grid.onOpen={opened.append($0)};grid.onChangeBlock={id,_,_ in changed.append(id)}
        let frame=grid.itemViews["past"]!.frame
        func point(_ hour:Double)->NSPoint{NSPoint(x:frame.midX,y:grid.geometry.y(hour:hour))}
        // The bottom edge sits in the freed hours: no resize there.
        try checks.check(name+" r9 freed drag: the finished block's bottom edge (in its freed hours) resizes nothing",
            grid.edge(at:NSPoint(x:frame.midX,y:frame.maxY-2))==nil && grid.pointerCursor(at:NSPoint(x:frame.midX,y:frame.maxY-2)) != .resizeUpDown)
        grid.mouseDown(with:mouse(.leftMouseDown,grid,point(12.3)))
        var creates=false;if case .create? = grid.gesture { creates=true }
        try checks.check(name+" r9 freed drag: a press on the freed hours prepares a new block, not a move or resize",creates)
        grid.mouseDragged(with:mouse(.leftMouseDragged,grid,point(13.75)))
        var span:(start:Date,end:Date,block:PlannerPlacement?)?
        if case let .create(day,from,to)? = grid.gesture { span=grid.createSpan(day:day,from:from,to:to) }
        try checks.check(name+" r9 freed drag: dragging draws a new block from 12:15, cut at the running block's 13:00 [\(String(describing:span.map{($0.start,$0.end)}))]",
            span?.start==at(12.25) && span?.end==at(13) && span?.block==nil)
        try shot(view,folder.appendingPathComponent("r9-arrastrar-en-hueco-libre-\(name).png"))
        grid.mouseUp(with:mouse(.leftMouseUp,grid,point(13.75)))
        let past=grid.state.items.first{$0.id=="past"}!
        try checks.check(name+" r9 freed drag: letting go drafts that block; the finished block is not moved or opened",
            grid.draft?.start==at(12.25) && grid.draft?.end==at(13) && grid.draftBlock==nil && changed.isEmpty && opened.isEmpty
            && past.start==at(11) && past.end==at(12.75))
        grid.endDraft()
        // Bottom edge press and drag: a new block too, never a resize.
        grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:frame.midX,y:frame.maxY-2)))
        var edgeCreates=false;if case .create? = grid.gesture { edgeCreates=true }
        grid.mouseDragged(with:mouse(.leftMouseDragged,grid,point(13.5)));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(13.5)))
        try checks.check(name+" r9 freed drag: pressing its bottom edge and dragging draws a new block, never resizes it",
            edgeCreates && changed.isEmpty && grid.state.items.first{$0.id=="past"}!.end==at(12.75) && grid.draft != nil)
        grid.endDraft()
        // A plain click on the freed hours, and on the worked part, still opens its card.
        grid.mouseDown(with:mouse(.leftMouseDown,grid,point(12.3)));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(12.3)))
        grid.mouseDown(with:mouse(.leftMouseDown,grid,point(11.3)));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(11.3)))
        try checks.check(name+" r9 freed drag: a plain click on the freed or the worked hours still opens the card [\(opened)]",opened==["past","past"] && grid.draft==nil)
        // Round 10: the worked part no longer moves it (its card opens; ↻ is the way back).
        grid.mouseDown(with:mouse(.leftMouseDown,grid,point(11.3)))
        var moves=false;if case .move? = grid.gesture { moves=true }
        grid.mouseUp(with:mouse(.leftMouseUp,grid,point(11.3)))
        try checks.check(name+" r9 freed drag: a press on its worked hours prepares no move (round 10)",!moves)
        window.close()
    }
}

/// The drop preview over the freed hours, from a provider that does what the composition does (a new block from the drop
/// time, an hour long, cut at the next item's start so it never overlaps), never a fixed stub.
private func freedDropPreviewChecks(_ folder:URL,_ checks:Checks)throws{
    for (name,dark) in [("light",false),("dark",true)]{
        let items=[earlyBlock(),liveBlock()]
        let (view,window)=scenePlanner(dark:dark,items:items)
        view.scroll(toHour:10.5)
        let grid=view.grid
        view.previewDrop={_,start,block in
            if let block,let item=items.first(where:{$0.id==block}){
                return PlannerDropPreview(start:item.start,end:item.end,action:"Añadir a «\(item.title)»")
            }
            let next=items.filter{$0.start>=start && $0.kind != .session}.map(\.start).min()
            let end=min(start.addingTimeInterval(3600),next ?? .distantFuture)
            return end>start ? PlannerDropPreview(start:start,end:end,action:"Bloque nuevo") : nil
        }
        let frame=grid.itemViews["past"]!.frame
        grid.showDrop(at:NSPoint(x:frame.midX,y:grid.geometry.y(hour:12.3)),taskID:"todoist:9")
        try checks.check(name+" r9 freed drop: the preview is a new block from 12:15 to the running block's 13:00, never over it [\(String(describing:grid.dropPreview))]",
            grid.dropPreview?.action=="Bloque nuevo" && grid.dropPreview?.start==at(12.25) && grid.dropPreview?.end==at(13))
        try shot(view,folder.appendingPathComponent("r9-soltar-en-hueco-libre-\(name).png"))
        window.close()
    }
}

private func runningDetail()->PlannerBlockDetail{
    var value=PlannerBlockDetail(id:"run",title:"Bloque de la mañana",when:"Lunes, 9 de noviembre · 13:00 – 15:00",color:Theme.deep,calendar:"Google · Personal",editable:false)
    value.listEditable=true;value.closable=true;value.running=true
    value.blockTasks=[PlannerBlockTask(id:"a",title:"Conectar pagos con Stripe",active:true),
        PlannerBlockTask(id:"b",title:"Práctica 4 · Bases de datos"),
        PlannerBlockTask(id:"c",title:"Llamar al seguro",outcome:.complete),PlannerBlockTask(id:"d",title:"Preparar la demo")]
    return value
}

/// Only the box completes, during a session and outside one; the active row's title does nothing; a switch is said
/// once («Ahora: «…»») and the active row's label says «Tarea activa»; the focused row's hint is compact.
private func boxOnlyChecks(_ folder:URL,_ checks:Checks)throws{
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=scenePlanner(dark:dark,items:[liveBlock(),sceneBlock])
        view.scroll(toHour:12)
        var current=runningDetail()
        view.detail={ $0=="run" ? current:nil }
        var switched:[String]=[],outcomes:[String]=[]
        // As the composition does: the switched task becomes the active one and the card follows.
        view.onBlockTaskSwitch={block,task in
            switched.append(task)
            for index in current.blockTasks.indices { current.blockTasks[index].active=current.blockTasks[index].id==task }
            view.showDetail(block)
        }
        view.onBlockTaskOutcome={outcomes.append("\($1):\($2.rawValue)")}
        view.showDetail("run")
        let card=view.card!
        let label={(index:Int) in card.checks[index].accessibilityLabel() ?? ""}
        try checks.check(name+" r9 active: the active row says «Tarea activa»; the others do not [\(label(0))]",
            label(0)=="«Conectar pagos con Stripe», Tarea activa" && !label(1).contains("Tarea activa") && !label(2).contains("Tarea activa"))
        try checks.check(name+" r9 box only: every row's title press is the title's, the box the check's",
            card.checks.allSatisfy{$0.boxOnly && $0.pressesTitle(at:NSPoint(x:30,y:$0.bounds.midY)) && !$0.pressesTitle(at:NSPoint(x:7,y:$0.bounds.midY))})
        // Active row (a): its title does nothing.
        card.checks[0].pressTitle()
        try checks.check(name+" r9 box only: the active row's title neither completes nor switches",outcomes.isEmpty && switched.isEmpty)
        try shot(view,folder.appendingPathComponent("r9-fila-activa-\(name).png"))
        // b's title switches, said once; a second click on it (now active) writes nothing.
        let b=card.checks[1]
        b.pressTitle()
        try checks.check(name+" r9 switch: b's title switches to it and VoiceOver hears «Ahora: «…»» once [\(card.announcements)]",
            switched==["b"] && card.announcements==["Ahora: «Práctica 4 · Bases de datos»"] && card.listTasks[1].active)
        try checks.check(name+" r9 switch: b's label now says «Tarea activa» and a's no longer",
            (b.accessibilityLabel() ?? "").hasSuffix(", Tarea activa") && !(card.checks[0].accessibilityLabel() ?? "").contains("Tarea activa"))
        b.pressTitle()
        try checks.check(name+" r9 box only: a second click on the title just switched to completes nothing",outcomes.isEmpty && switched==["b"])
        view.showDetail("run")
        try checks.check(name+" r9 switch: a later refresh says nothing again",card.announcements.count==1)
        // The box, Space and VoiceOver's press still complete.
        b.performClick(nil)
        try checks.check(name+" r9 box only: the box still completes the active task",outcomes==["b:complete"])
        _ = card.checks[3].accessibilityPerformPress()
        try checks.check(name+" r9 box only: VoiceOver's press on the check completes it",outcomes.last=="d:complete")
        // S and the VoiceOver action are announced too.
        window.makeFirstResponder(card.checks[3])
        _ = view.handleKey(key(1,chars:"s",window:window))
        try checks.check(name+" r9 switch: S switches and is announced [\(card.announcements)]",switched.last=="d" && card.announcements.last=="Ahora: «Preparar la demo»" && card.announcements.count==2)
        _ = card.checks[0].accessibilityCustomActions()!.first{$0.name=="Cambiar a esta tarea"}!.handler!()
        try checks.check(name+" r9 switch: the VoiceOver action switches and is announced",switched.last=="a" && card.announcements.last=="Ahora: «Conectar pagos con Stripe»" && card.announcements.count==3)
        // Focused switchable row (the title round 8 cut): compact hint, whole title (evidence).
        window.makeFirstResponder(card.checks[1])
        let row=card.listTasks[1]
        let whole=PlannerText.ellipsized(row.title,width:card.titleRoom(row),font:PlannerBlockCard.taskFont)==row.title
        try checks.check(name+" r9 hint: the focused row shows the compact «Cambiar · S» and keeps its whole title [room \(card.titleRoom(row))]",
            card.showsSwitchHint(row) && PlannerBlockCard.switchHint=="Cambiar · S" && whole)
        try checks.check(name+" r9 hint: the whole name stays in help and VoiceOver",
            (card.checks[1].accessibilityHelp() ?? "").hasSuffix("S: Cambiar a esta tarea") && (card.checks[1].toolTip ?? "").contains("Cambiar a esta tarea"))
        try shot(view,folder.appendingPathComponent("r9-fila-enfocada-pista-compacta-\(name).png"))
        window.close()
    }
    // Outside a running block the box alone completes too: the title does nothing.
    let (view,window)=scenePlanner()
    var value=sceneDetail(tasks:[PlannerBlockTask(id:"x",title:"Revisar la PR"),PlannerBlockTask(id:"y",title:"Preparar la demo",outcome:.complete)])
    value.closable=true
    view.detail={ $0=="focus" ? value:nil }
    var outcomes:[String]=[]
    view.onBlockTaskOutcome={outcomes.append("\($1):\($2.rawValue)")}
    view.showDetail("focus")
    let card=view.card!
    card.checks[0].pressTitle();card.checks[1].pressTitle()
    try checks.check("r9 box only: outside a session a title press neither completes nor reopens",outcomes.isEmpty)
    card.checks[0].performClick(nil);card.checks[1].performClick(nil)
    try checks.check("r9 box only: outside a session the box completes and reopens as before",outcomes==["x:complete","y:missed"])
    try checks.check("r9 box only: the tooltip names the box",(card.checks[0].toolTip ?? "").hasPrefix("La casilla la completa") && (card.checks[0].toolTip ?? "").hasSuffix("⌘O: Abrir tarea"))
    window.close()
    _ = value
}

/// `PlannerBlockDetail.switchTitle` names the switch in the row menu, help, tooltip and VoiceOver action.
private func switchTitleChecks(_ checks:Checks)throws{
    try checks.check("r9 switch title: «Cambiar a esta tarea» by default",
        PlannerBlockDetail(id:"x",title:"",when:"",color:Theme.deep,calendar:"").switchTitle=="Cambiar a esta tarea" && PlannerBlockCard.switchTitle=="Cambiar a esta tarea")
    let (view,window)=scenePlanner(items:[liveBlock(),sceneBlock])
    var value=runningDetail();value.switchTitle="Reanudar y cambiar"
    view.detail={ $0=="run" ? value:nil }
    var switched:[String]=[]
    view.onBlockTaskSwitch={switched.append($1)}
    view.showDetail("run")
    let b=view.card!.checks[1]
    let names=(b.accessibilityCustomActions() ?? []).map(\.name)
    try checks.check("r9 switch title: paused, the menu, VoiceOver action, help and tooltip say «Reanudar y cambiar» [\(names)]",
        b.menu?.items.first?.title=="Reanudar y cambiar" && names.first=="Reanudar y cambiar" && !names.contains("Cambiar a esta tarea")
        && (b.accessibilityHelp() ?? "").hasSuffix("S: Reanudar y cambiar") && (b.toolTip ?? "").contains("Reanudar y cambiar"))
    (b.menu!.items[0] as! PlannerMenuItem).run()
    try checks.check("r9 switch title: its menu item still switches",switched==["b"])
    window.close()
}

/// ⌘D, ⌘E, ⌫ and ⌥↑/⌥↓ follow the menu's rule (`detail(id)?.editable ?? item.editable`): a worked block takes none.
private func shortcutRuleChecks(_ checks:Checks)throws{
    let (view,window)=scenePlanner(items:[earlyBlock(),sceneBlock])
    view.detail={ id in PlannerBlockDetail(id:id,title:id,when:"",color:Theme.deep,calendar:"Google · Personal",editable:id=="focus") }
    var log:[String]=[]
    view.onDuplicate={log.append("dup:"+$0)};view.onEdit={log.append("edit:"+$0)};view.onDelete={log.append("del:"+$0)}
    view.onChangeBlock={id,_,_ in log.append("change:"+id)}
    let grid=view.grid
    window.makeFirstResponder(grid);grid.select("past",grip:false)
    let refused=[key(2,chars:"d",flags:.command,window:window),key(14,chars:"e",flags:.command,window:window),
        key(51,chars:"\u{7f}",window:window),key(125,flags:.option,window:window)].map{grid.handleKey($0)}
    try checks.check("r9 shortcuts: a worked block (read-only card) takes no ⌘D, ⌘E, ⌫ or ⌥↓ [\(refused) \(log)]",refused.allSatisfy{!$0} && log.isEmpty)
    grid.select("focus",grip:false)
    let taken=[key(2,chars:"d",flags:.command,window:window),key(14,chars:"e",flags:.command,window:window)].map{grid.handleKey($0)}
    try checks.check("r9 shortcuts: an editable block still takes ⌘D and ⌘E [\(log)]",taken.allSatisfy{$0} && log==["dup:focus","edit:focus"])
    // No detail for the item: its own `editable` decides, as in the menu.
    view.detail={ _ in nil };grid.select("past",grip:false)
    try checks.check("r9 shortcuts: with no card detail the item's own editable decides (⌘D)",grid.handleKey(key(2,chars:"d",flags:.command,window:window)) && log.last=="dup:past")
    window.close()
}

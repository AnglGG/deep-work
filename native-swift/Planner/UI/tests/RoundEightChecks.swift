import AppKit
@testable import PlannerUI

/// Round 8 of the audit: a block finished early frees its hours after its session (a drop or a double click there is a
/// new block, never a task of the finished one); «Cambiar a esta tarea» on the running block's rows; ↵ and VoiceOver's
/// press move the focus into the card and closing gives it back to the block, with ⌫ never reaching the calendar while
/// the card is open; VoiceOver hears «Terminado» / «Se puede reanudar»; the menu of a worked block hides the event's fields.
func roundEightChecks(_ root:URL,_ checks:Checks)throws{
    let folder=root.appendingPathComponent("ronda8",isDirectory:true)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    try freedTimeChecks(folder,checks)
    try switchTaskChecks(folder,checks)
    try cardFocusChecks(folder,checks)
    try finishedVoiceOverChecks(checks)
    try workedMenuChecks(checks)
}

/// Finished at 12:00 (session 11:00 – 12:00) though planned until 12:45; ↻ still offered.
private func earlyBlock(sessionEnd:Double=12)->PlannerItem{
    var item=PlannerItem(id:"past",kind:.block,title:"Correo y avisos",start:at(11),end:at(12.75),depth:.shallow,editable:true)
    item.finished=true;item.resumable=true;item.session=span(11,sessionEnd);item.realMinutes=Int((sessionEnd-11)*60);return item
}
private func liveBlock()->PlannerItem{
    var item=PlannerItem(id:"run",kind:.block,title:"Bloque de la mañana",start:at(13),end:at(15),depth:.deep,editable:true)
    item.active=true;item.session=span(13,13.5);return item
}

/// The freed hours of a finished block take a drop and a double click as free time does; its worked hours, and the
/// running block's remaining hours, still take the task into the block. Preview and drop agree (one `dropTarget`).
private func freedTimeChecks(_ folder:URL,_ checks:Checks)throws{
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=scenePlanner(dark:dark,items:[earlyBlock(),liveBlock()])
        view.scroll(toHour:10.5)
        let grid=view.grid
        var previews:[(Date,String?)]=[],dropped:[(String,Date)]=[],joined:[(String,String)]=[]
        view.previewDrop={_,start,block in
            previews.append((start,block))
            return PlannerDropPreview(start:start,end:start.addingTimeInterval(3600),action:block==nil ? "Bloque nuevo":"Añadir al bloque")
        }
        view.onDropTask={dropped.append(($0,$1))};view.onDropTaskInBlock={joined.append(($0,$1))}
        let pasteboard=NSPasteboard(name:NSPasteboard.Name("planner-r8-drop-\(ProcessInfo.processInfo.processIdentifier)"))
        pasteboard.clearContents();pasteboard.writeObjects([PlannerPasteboard.item(taskID:"todoist:9")])
        let frame=grid.itemViews["past"]!.frame
        func point(_ hour:Double)->NSPoint{NSPoint(x:frame.midX,y:grid.geometry.y(hour:hour))}
        try checks.check(name+" r8 freed: the finished block keeps its planned outline to 12:45 and frees the time after 12:00",
            frame.maxY>=grid.geometry.y(hour:12.75)-1 && earlyBlock().freedFrom==at(12) && earlyBlock().occupiedEnd==at(12) && liveBlock().freedFrom==nil)
        // Worked part: the task joins the finished block, as before.
        grid.showDrop(at:point(11.5),taskID:"todoist:9")
        try checks.check(name+" r8 freed: over its worked hours the preview and the drop still go into the block",grid.dropPreview?.action=="Añadir al bloque"
            && previews.last?.1=="past" && grid.acceptDrop(pasteboard,at:point(11.5)) && joined.last?.1=="past" && dropped.isEmpty)
        // Freed part: a new block at that time.
        grid.showDrop(at:point(12.25),taskID:"todoist:9")
        try checks.check(name+" r8 freed: over its freed hours the preview is a new block at 12:15 [\(previews.last.map{"\($0.0) \($0.1 ?? "nil")"} ?? "")]",
            grid.dropPreview?.action=="Bloque nuevo" && previews.last?.1==nil && previews.last?.0==at(12.25) && grid.dropTime==at(12.25))
        try shotView(view,folder.appendingPathComponent("r8-terminado-pronto-hueco-libre-\(name).png"))
        let joinedBefore=joined.count
        try checks.check(name+" r8 freed: dropped there, the caller gets a new block at 12:15, never the finished block",
            grid.acceptDrop(pasteboard,at:point(12.25)) && dropped.last?.0=="todoist:9" && dropped.last?.1==at(12.25) && joined.count==joinedBefore)
        // The running block's remaining hours still take the task into it.
        let run=grid.itemViews["run"]!.frame
        try checks.check(name+" r8 freed: the running block's remaining hours still take the task into it",
            grid.dropTarget(at:NSPoint(x:run.midX,y:grid.geometry.y(hour:14.5)))?.block=="run")
        // Double click on the freed hours: a block draft there, not a task of the finished block.
        grid.mouseDown(with:mouse(.leftMouseDown,grid,point(12.3)));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(12.3)))
        grid.mouseDown(with:mouse(.leftMouseDown,grid,point(12.3),clicks:2))
        let freedDraft=grid.draft
        try checks.check(name+" r8 freed: a double click on the freed hours drafts a new block from 12:15, not a task of the finished block",
            freedDraft != nil && grid.draftBlock==nil && freedDraft!.start==at(12.25) && freedDraft!.end>freedDraft!.start && view.card==nil)
        grid.endDraft()
        grid.mouseDown(with:mouse(.leftMouseDown,grid,point(11.3)));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(11.3)))
        grid.mouseDown(with:mouse(.leftMouseDown,grid,point(11.3),clicks:2))
        // Round 10: the worked part of a finished block takes no task; one or two clicks open its card.
        try checks.check(name+" r8 freed: a double click on its worked hours adds no task to it (round 10)",grid.draft==nil && grid.draftBlock==nil)
        grid.endDraft()
        pasteboard.releaseGlobally()
        window.close()
    }
    // A session that ended off the quarter (12:07): the drop just after it never starts inside the worked time.
    let (view,window)=scenePlanner(items:[earlyBlock(sessionEnd:12+7/60.0)])
    view.scroll(toHour:10.5)
    let grid=view.grid,frame=grid.itemViews["past"]!.frame
    let target=grid.dropTarget(at:NSPoint(x:frame.midX,y:grid.geometry.y(hour:12+7.3/60.0)))
    try checks.check("r8 freed: after a session ending at 12:07 the drop starts at 12:07, not on the 12:00 quarter [\(String(describing:target))]",
        target?.block==nil && target?.date==at(12+7/60.0))
    let free=grid.freeSpan(day:0,from:at(12.25),to:at(13.25))
    try checks.check("r8 freed: a new block over the freed hours is not cut by the finished block [\(free)]",free.start==at(12.25) && free.end==at(13.25))
    window.close()
}

/// The view as drawn, in the window's own colour space (never a device one).
private func shotView(_ view:NSView,_ url:URL)throws{
    view.layoutSubtreeIfNeeded()
    let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:rep)
    try rep.representation(using:.png,properties:[:])!.write(to:url)
}

private func runningDetail(running:Bool=true)->PlannerBlockDetail{
    var value=PlannerBlockDetail(id:"run",title:"Bloque de la mañana",when:"Lunes, 9 de noviembre · 13:00 – 15:00",color:Theme.deep,calendar:"Google · Personal",editable:false)
    value.listEditable=true;value.closable=true;value.running=running
    value.blockTasks=[PlannerBlockTask(id:"a",title:"Conectar pagos con Stripe",active:true),PlannerBlockTask(id:"b",title:"Práctica 4 · Bases de datos"),
        PlannerBlockTask(id:"c",title:"Llamar al seguro",outcome:.complete),PlannerBlockTask(id:"d",title:"Preparar la demo")]
    return value
}

/// «Cambiar a esta tarea»: only on the running block, never on a done row or the active one; a title click, S, the menu
/// item and the VoiceOver action switch; the box still completes.
private func switchTaskChecks(_ folder:URL,_ checks:Checks)throws{
    try checks.check("r8 switch: PlannerBlockDetail.running is off by default",
        !PlannerBlockDetail(id:"x",title:"",when:"",color:Theme.deep,calendar:"").running)
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=scenePlanner(dark:dark,items:[liveBlock(),sceneBlock])
        view.scroll(toHour:12)
        var current=runningDetail()
        view.detail={ $0=="run" ? current:nil }
        var switched:[String]=[],outcomes:[String]=[]
        view.onBlockTaskSwitch={switched.append("\($0):\($1)")}
        view.onBlockTaskOutcome={outcomes.append("\($0):\($1):\($2.rawValue)")}
        view.showDetail("run")
        let card=view.card!
        let (a,b,c,d)=(card.checks[0],card.checks[1],card.checks[2],card.checks[3])
        try checks.check(name+" r8 switch: offered on open rows that are not active (b, d), not on the active (a) or the done (c)",
            b.onTitlePress != nil && d.onTitlePress != nil && a.onTitlePress==nil && c.onTitlePress==nil
            && b.onSwitchKey != nil && a.onSwitchKey==nil && c.onSwitchKey==nil)
        let names={(button:BlockButton) in (button.accessibilityCustomActions() ?? []).map(\.name)}
        try checks.check(name+" r8 switch: VoiceOver gets «Cambiar a esta tarea» first on b, never on a or c [\(names(b)) \(names(a)) \(names(c))]",
            names(b)==["Cambiar a esta tarea","Abrir tarea","Sacar del bloque"] && names(a)==["Abrir tarea","Sacar del bloque"] && names(c)==["Abrir tarea","Sacar del bloque"])
        try checks.check(name+" r8 switch: the row menu leads with «Cambiar a esta tarea» (S) only where offered",
            b.menu?.items.map(\.title)==["Cambiar a esta tarea","Abrir tarea","Sacar del bloque"] && b.menu?.items.first?.keyEquivalent=="s"
            && a.menu?.items.map(\.title)==["Abrir tarea","Sacar del bloque"] && c.menu?.items.map(\.title)==["Abrir tarea","Sacar del bloque"])
        // The title switches; the box completes.
        // Round 9: the active row's title is the title's too, and does nothing (only the box completes).
        try checks.check(name+" r8 switch: a press on the title is the title's, on the box the check's",
            b.pressesTitle(at:NSPoint(x:30,y:b.bounds.midY)) && !b.pressesTitle(at:NSPoint(x:7,y:b.bounds.midY)) && a.pressesTitle(at:NSPoint(x:30,y:a.bounds.midY)) && a.onTitlePress==nil)
        b.pressTitle()
        try checks.check(name+" r8 switch: clicking b's title switches to it and completes nothing",switched==["run:b"] && outcomes.isEmpty)
        b.performClick(nil)
        try checks.check(name+" r8 switch: b's box still completes it and does not switch",outcomes==["run:b:complete"] && switched==["run:b"])
        // S on the focused row, the menu item and the VoiceOver action.
        window.makeFirstResponder(d)
        try checks.check(name+" r8 switch: S on the focused row switches",view.handleKey(key(1,chars:"s",window:window)) && switched.last=="run:d")
        d.keyDown(with:key(1,chars:"s",window:window))
        try checks.check(name+" r8 switch: S reaching the row itself does the same",switched.count==3 && switched.last=="run:d")
        (b.menu!.items[0] as! PlannerMenuItem).run()
        _ = b.accessibilityCustomActions()!.first!.handler!()
        try checks.check(name+" r8 switch: the menu item and the VoiceOver action switch",switched.suffix(2)==["run:b","run:b"])
        window.makeFirstResponder(a)
        try checks.check(name+" r8 switch: S on the active row does nothing",!view.handleKey(key(1,chars:"s",window:window)) && switched.count==5)
        // Focused row: «Cambiar a esta tarea · S» at its right (evidence).
        window.makeFirstResponder(b)
        try checks.check(name+" r8 switch: the focused switchable row shows its hint; the active one never",card.showsSwitchHint(card.listTasks[1]) && !card.showsSwitchHint(card.listTasks[0]))
        try shotView(view,folder.appendingPathComponent("r8-cambiar-a-esta-tarea-\(name).png"))
        // Not running: nothing to switch, the rows are as before.
        current=runningDetail(running:false);view.showDetail("run")
        try checks.check(name+" r8 switch: a block that is not running offers no switch",view.card!.checks.allSatisfy{$0.onTitlePress==nil && $0.onSwitchKey==nil
            && !(($0.accessibilityCustomActions() ?? []).contains{$0.name=="Cambiar a esta tarea"})} && !view.card!.showsSwitchHint(view.card!.listTasks[1]))
        window.close()
    }
}

/// ↵ and VoiceOver's press put the focus on the card's first row (or «+ Añadir tarea»); esc and ✕ give it back to the
/// block; a click leaves it on the calendar. While the card is open ⌫ never deletes the block.
private func cardFocusChecks(_ folder:URL,_ checks:Checks)throws{
    for (name,dark) in [("light",false),("dark",true)]{
        let (view,window)=scenePlanner(dark:dark)
        var value=sceneDetail(tasks:[PlannerBlockTask(id:"x",title:"Revisar la PR"),PlannerBlockTask(id:"y",title:"Preparar la demo")])
        value.closable=true
        var current=value
        view.detail={ $0=="focus" ? current:nil }
        var deleted:[String]=[],removed:[String]=[]
        view.onDelete={deleted.append($0)};view.onBlockTaskRemove={removed.append("\($0):\($1)")}
        let grid=view.grid
        window.makeFirstResponder(grid);grid.select("focus",grip:false)
        try checks.check(name+" r8 focus: ↵ opens the card with the focus on its first row",
            view.handleKey(key(36,chars:"\r",window:window)) && view.card != nil && window.firstResponder===view.card!.checks[0])
        try shotView(view,folder.appendingPathComponent("r8-ficha-abierta-con-enter-foco-\(name).png"))
        try checks.check(name+" r8 focus: esc closes it and gives the focus back to the block, still selected",
            view.handleKey(key(53,window:window)) && view.card==nil && window.firstResponder===grid && view.selectedID=="focus")
        try checks.check(name+" r8 focus: VoiceOver's press opens it with the focus on its first row",
            grid.itemViews["focus"]!.accessibilityPerformPress() && window.firstResponder===view.card?.checks[0])
        view.card!.close.performClick(nil)
        try checks.check(name+" r8 focus: ✕ gives the focus back to the block",view.card==nil && window.firstResponder===grid && view.selectedID=="focus")
        // A click opens it and leaves the focus on the calendar.
        let frame=grid.itemViews["focus"]!.frame,center=NSPoint(x:frame.midX,y:frame.minY+20)
        grid.mouseDown(with:mouse(.leftMouseDown,grid,center));grid.mouseUp(with:mouse(.leftMouseUp,grid,center))
        try checks.check(name+" r8 focus: a click opens the card and keeps the focus on the calendar",view.card != nil && window.firstResponder===grid)
        // ⌫ while the card is open never reaches the block, with the focus on the calendar or on the card.
        try checks.check(name+" r8 focus: ⌫ with the card open (focus on the calendar) deletes nothing",
            !view.handleKey(key(51,chars:"\u{7f}",window:window)) && deleted.isEmpty)
        try checks.check(name+" r8 focus: ⌫ reaching the calendar itself deletes nothing either",!grid.handleKey(key(51,chars:"\u{7f}",window:window)) && deleted.isEmpty)
        window.makeFirstResponder(view.card!.close)
        try checks.check(name+" r8 focus: ⌫ on a card control that is no row does nothing",!view.handleKey(key(51,chars:"\u{7f}",window:window)) && deleted.isEmpty && removed.isEmpty)
        window.makeFirstResponder(view.card!.checks[1])
        try checks.check(name+" r8 focus: ⌫ on a focused row of an editable list takes it out of the block",
            view.handleKey(key(51,chars:"\u{7f}",window:window)) && removed==["focus:y"] && deleted.isEmpty)
        current.listEditable=false;view.showDetail("focus");window.makeFirstResponder(view.card!.checks[1])
        try checks.check(name+" r8 focus: ⌫ on a row of a read-only list does nothing",
            !view.handleKey(key(51,chars:"\u{7f}",window:window)) && removed.count==1 && deleted.isEmpty)
        view.closeDetail()
        try checks.check(name+" r8 focus: closing from the caller gives the focus back too",window.firstResponder===grid)
        // Card closed: ⌫ deletes the selected own block again.
        try checks.check(name+" r8 focus: with the card closed ⌫ deletes the selected block as before",
            view.handleKey(key(51,chars:"\u{7f}",window:window)) && deleted==["focus"])
        // An empty editable list: the focus on «+ Añadir tarea»; nothing to focus but ✕: ✕.
        current=sceneDetail(tasks:[]);grid.select("focus",grip:false)
        _ = view.handleKey(key(36,chars:"\r",window:window))
        try checks.check(name+" r8 focus: an empty list puts the focus on «+ Añadir tarea»",window.firstResponder===view.card?.addTasks)
        _ = view.handleKey(key(53,window:window))
        current.editable=false
        _ = view.handleKey(key(36,chars:"\r",window:window))
        try checks.check(name+" r8 focus: a read-only card with no rows puts it on ✕",window.firstResponder===view.card?.close)
        try checks.check(name+" r8 focus: the trash no longer names ⌫",view.card!.delete.accessibilityLabel()=="Eliminar")
        window.close()
    }
}

/// «Terminado» and «Se puede reanudar» in the block's VoiceOver label, with or without task rows; nothing for a running one.
private func finishedVoiceOverChecks(_ checks:Checks)throws{
    var locked=earlyBlock();locked.id="locked";locked.resumable=false;locked.start=at(8);locked.end=at(9);locked.session=span(8,8.5)
    var parts=earlyBlock();parts.id="parts";parts.start=at(16);parts.end=at(17.5);parts.session=span(16,17)
    parts.parts=[PlannerBlockPart(id:"p1",title:"Leer el enunciado",done:true),PlannerBlockPart(id:"p2",title:"Escribir la memoria")]
    parts.subtitle="2 tareas · 1 h de 1 h 30"
    let (view,window)=scenePlanner(items:[earlyBlock(),locked,parts,liveBlock()])
    let grid=view.grid
    let label={(id:String) in grid.itemViews[id]?.accessibilityLabel() ?? ""}
    try checks.check("r8 VoiceOver: a resumable finished block says «Terminado» and «Se puede reanudar» [\(label("past"))]",
        label("past").contains("Terminado") && label("past").contains("Se puede reanudar"))
    try checks.check("r8 VoiceOver: one that cannot go on says only «Terminado» [\(label("locked"))]",
        label("locked").contains("Terminado") && !label("locked").contains("Se puede reanudar"))
    try checks.check("r8 VoiceOver: a finished block with several tasks says both too [\(label("parts"))]",
        label("parts").contains("Terminado") && label("parts").contains("Se puede reanudar") && label("parts").contains("2 tareas"))
    try checks.check("r8 VoiceOver: the running block is not «Terminado» [\(label("run"))]",
        !label("run").contains("Terminado") && !label("run").contains("reanudar"))
    window.close()
}

/// A worked block (own item, read-only card) keeps Abrir, Copiar, Pegar and ↻ in its menu, without Editar, Duplicar,
/// Color or Eliminar; an editable one keeps them all; a foreign event offers no event-field action and no stray separator.
private func workedMenuChecks(_ checks:Checks)throws{
    let event=PlannerItem(id:"meet",kind:.event,title:"Reunión",start:at(16),end:at(17))
    let (view,window)=scenePlanner(items:[earlyBlock(),liveBlock(),sceneBlock,event])
    view.detail={ id in
        var value=PlannerBlockDetail(id:id,title:id,when:"",color:Theme.deep,calendar:"Google · Personal",editable:id=="focus")
        value.listEditable=id != "meet";return value
    }
    let grid=view.grid
    let titles={(id:String) in grid.contextMenu(for:grid.state.items.first{$0.id==id}).items.filter{!$0.isSeparatorItem}.map(\.title)}
    try checks.check("r8 menu: the worked finished block offers Abrir, Copiar, Pegar and ↻ only [\(titles("past"))]",
        titles("past")==["Abrir","Copiar","Pegar",PlannerStartButton.resumeLabel])
    try checks.check("r8 menu: the running block offers Abrir, Copiar, Pegar and Terminar only [\(titles("run"))]",
        titles("run")==["Abrir","Copiar","Pegar",PlannerStartButton.finishLabel])
    try checks.check("r8 menu: an editable block keeps Editar, Duplicar, Color and Eliminar [\(titles("focus"))]",
        titles("focus")==["Abrir","Editar","Duplicar","Copiar","Pegar","Empezar ahora","Color","Eliminar"])
    let foreign=grid.contextMenu(for:event)
    try checks.check("r8 menu: a foreign event offers Abrir, Copiar, Pegar and ends on no separator [\(foreign.items.map(\.title))]",
        foreign.items.filter{!$0.isSeparatorItem}.map(\.title)==["Abrir","Copiar","Pegar"] && foreign.items.last?.isSeparatorItem==false)
    window.close()
}

import AppKit
@testable import PlannerUI

/// Round 3 of the audit on the block card and the drop: «Sacar del bloque» (×, VoiceOver action, ⌫), the card updated
/// in place after a check (same view, scroll offset and focused row by id), the fixed header with the title and time,
/// the focus outline and checks as checkboxes, and a task dropped on the now line starting now.
func cardAuditChecks(_ root:URL,_ checks:Checks)throws{
    try removeChecks(root,checks)
    try inPlaceChecks(root,checks)
    try headerAndFocusChecks(root,checks)
    try nowDropChecks(root,checks)
}

private let auditTitles=["Conectar pagos con Stripe","Revisar PR de marketing-hub","Práctica 4 · Bases de datos","Llamar al seguro","Preparar la demo",
    "Escribir el changelog","Actualizar dependencias","Responder a Marta","Leer el paper de atención","Corregir el onboarding",
    "Exportar métricas","Cerrar la semana"]
private func twelveTasks(editable:Bool=true)->PlannerBlockDetail{
    var detail=PlannerBlockDetail(id:"focus",title:"Bloque de foco de la tarde",when:"Lunes, 9 de noviembre · 15:00 – 17:00",color:Theme.deep,
        calendar:"Google · Personal",editable:editable)
    detail.blockTasks=auditTitles.enumerated().map{PlannerBlockTask(id:"t\($0)",title:$1,outcome:$0<2 ? .complete:nil,active:$0==3)}
    return detail
}
private let focusBlock=PlannerItem(id:"focus",kind:.block,title:"Bloque de foco de la tarde",start:at(15),end:at(17),depth:.deep,editable:true)
private func cardView(_ detail:@escaping ()->PlannerBlockDetail,dark:Bool=true)->(PlannerView,NSWindow){
    let view=PlannerView(state:state(.day,items:[focusBlock]));view.frame=NSRect(x:0,y:0,width:1110,height:430)
    let window=host(view,dark:dark);view.scroll(toHour:14)
    view.detail={ $0=="focus" ? detail():nil }
    view.showDetail("focus")
    return (view,window)
}

/// «Sacar del bloque»: the row's «×» (hidden until hover or focus), the VoiceOver action and ⌫ on the focused row send
/// block and task ids; ⌫ never deletes the block. The linked task's box has the same. Read-only blocks offer none.
private func removeChecks(_ root:URL,_ checks:Checks)throws{
    var detail=twelveTasks()
    detail.task=PlannerBlockDetail.Task(id:"linked",title:"Bloque de foco · tarea enlazada",subtitle:"Deep Work · Todoist",logo:nil)
    let (view,window)=cardView({detail})
    var removed:[String]=[],deleted:[String]=[]
    view.onBlockTaskRemove={removed.append("\($0):\($1)")};view.onDelete={deleted.append($0)}
    let card=view.card!
    try checks.check("remove: one «×» per row, all hidden until a row is hovered or focused",card.removes.count==12
        && card.removes.allSatisfy{$0.isHidden && $0.superview===card.body} && card.removeTask.isHidden && card.removeTask.superview===card.body)
    card.hover("t5")
    try checks.check("remove: hovering a row shows only its «×», at the row's right, clear of the title",!card.removes[5].isHidden
        && card.removes.enumerated().allSatisfy{$0.offset==5 || $0.element.isHidden}
        && card.removes[5].frame.minX>=card.checks[5].frame.maxX && card.removes[5].frame.maxX<=PlannerBlockCard.width-12
        && abs(card.removes[5].frame.midY-card.checks[5].frame.midY)<0.5)
    card.layoutSubtreeIfNeeded();card.scroll.contentView.scroll(to:NSPoint(x:0,y:card.checks[5].frame.minY-80));card.scroll.reflectScrolledClipView(card.scroll.contentView)
    try snapshot(view,root.appendingPathComponent("card-remove-hover.png"))
    card.removes[5].performClick(nil)
    try checks.check("remove: the «×» sends block and task",removed==["focus:t5"])
    let action=card.checks[2].accessibilityCustomActions()?.first{$0.name=="Sacar del bloque"}
    _ = action?.handler?()
    try checks.check("remove: each row offers «Sacar del bloque» to VoiceOver",action != nil && removed==["focus:t5","focus:t2"])
    window.makeFirstResponder(card.checks[4])
    try checks.check("remove: a focused row shows its «×»",!card.removes[4].isHidden && card.focusedTask=="t4")
    try checks.check("remove: ⌫ on the focused row takes it out of the block, not the block",view.handleKey(key(51,chars:"\u{7f}",window:window))
        && removed.last=="focus:t4" && deleted.isEmpty)
    card.checks[4].keyDown(with:key(117,chars:"\u{f728}",window:window))
    try checks.check("remove: ⌦ reaching the row itself does the same",removed.last=="focus:t4" && removed.count==4)
    window.makeFirstResponder(card.task)
    try checks.check("remove: the linked task shows its «×» on focus, ⌫ and VoiceOver take it out",!card.removeTask.isHidden
        && view.handleKey(key(51,chars:"\u{7f}",window:window)) && removed.last=="focus:linked"
        && card.task.accessibilityCustomActions()?.contains{$0.name=="Sacar del bloque"}==true)
    card.removeTask.performClick(nil)
    try checks.check("remove: the linked task's «×» sends it",removed.last=="focus:linked" && removed.count==6)
    // The caller takes t4 out and shows the card again: the same card, the focus on the row now in its place.
    window.makeFirstResponder(card.checks[4])
    detail.blockTasks.removeAll{$0.id=="t4"}
    view.showDetail("focus")
    try checks.check("remove: the card updates in place and the focus moves to the next row",view.card===card && card.checks.count==11
        && window.firstResponder===card.checks[4] && card.listTasks[4].id=="t5" && card.removes.count==11)
    window.close()
    // Read-only: no «×», no action and ⌫ is left alone.
    let readOnly=twelveTasks(editable:false)
    let (lockedView,lockedWindow)=cardView({readOnly})
    var lockedRemoved=0;lockedView.onBlockTaskRemove={_,_ in lockedRemoved+=1}
    let locked=lockedView.card!
    lockedWindow.makeFirstResponder(locked.checks[3])
    try checks.check("remove: read-only blocks offer no «Sacar del bloque»",locked.removes.isEmpty
        && !(locked.checks[3].accessibilityCustomActions() ?? []).contains{$0.name=="Sacar del bloque"} && !lockedView.handleKey(key(51,chars:"\u{7f}",window:lockedWindow)) && lockedRemoved==0)
    lockedWindow.close()
}

/// A check on row 11 of 12 with the list scrolled to the bottom: the caller marks it and shows the card again; the card is
/// the same view, at the same offset, with the same row focused and its check on.
private func inPlaceChecks(_ root:URL,_ checks:Checks)throws{
    var detail=twelveTasks()
    let (view,window)=cardView({detail})
    let card=view.card!,clip=card.scroll.contentView
    view.onBlockTaskOutcome={block,task,outcome in
        if let index=detail.blockTasks.firstIndex(where:{$0.id==task}){detail.blockTasks[index].outcome=outcome == .complete ? .complete:nil}
        view.showDetail(block)
    }
    window.makeFirstResponder(card.checks[10]);card.settleScroll()
    let offset=clip.bounds.minY
    try checks.check("in place: row 11 of 12 focused with the list scrolled down",offset>0 && clip.bounds.contains(card.checks[10].frame))
    let check=card.checks[10]
    check.performClick(nil)
    try checks.check("in place: the check keeps the card, its offset and the focused row by id",view.card===card && abs(clip.bounds.minY-offset)<0.5
        && window.firstResponder===check && card.checks[10]===check && card.focusedTask=="t10")
    try checks.check("in place: the row shows done, also to VoiceOver",card.listTasks[10].done && (check.accessibilityValue() as? NSNumber)==1
        && check.accessibilityRole() == .checkBox)
    try snapshot(view,root.appendingPathComponent("card-in-place-after-check.png"))
    check.performClick(nil)
    try checks.check("in place: pressing again reopens it, still in place",view.card===card && !card.listTasks[10].done
        && (check.accessibilityValue() as? NSNumber)==0 && abs(clip.bounds.minY-offset)<0.5 && window.firstResponder===check)
    window.close()
}

private func pixels(_ view:NSView)->NSBitmapImageRep{
    view.layoutSubtreeIfNeeded()
    let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:bitmap);return bitmap
}
private func pixel(_ bitmap:NSBitmapImageRep,_ view:NSView,_ point:NSPoint)->NSColor{
    let scale=CGFloat(bitmap.pixelsWide)/view.bounds.width
    return bitmap.colorAt(x:Int(point.x*scale),y:Int(point.y*scale))!
}

/// The fixed header (title and time under the toolbar, hairline once scrolled, rows only below it) and the focus
/// outline around the whole focused row, ≥ 3:1 against the card in light, dark and «Aumentar contraste».
private func headerAndFocusChecks(_ root:URL,_ checks:Checks)throws{
    for (name,dark,high) in [("light",false,false),("dark",true,false),("light-high",false,true),("dark-high",true,true)]{
        Theme.systemIncreasesContrast=high;defer{Theme.systemIncreasesContrast=false}
        let detail=twelveTasks()
        let (view,window)=cardView({detail},dark:dark)
        let card=view.card!,clip=card.scroll.contentView
        try checks.check(name+" header: the title and time sit fixed under the toolbar, the rows scroll only below it",
            card.headerHeight>PlannerBlockCard.headHeight+40 && abs(card.scroll.frame.minY-card.headerHeight)<0.01
            && !card.rows().contains{$0.row == .calendar && $0.y<0} && card.rows().first.map{$0.y>0} == true
            && card.checks.allSatisfy{$0.superview===card.body} && [card.edit,card.close].allSatisfy{$0.frame.maxY<=PlannerBlockCard.headHeight})
        try checks.check(name+" header: no hairline while the list is at the top",card.scrolls && !card.showsSeparator)
        // Nothing of the rows is drawn above the scroll view: the clip starts at the hairline's bottom.
        let visible=card.scroll.convert(card.scroll.contentView.frame,to:card)
        let background=pixel(pixels(card),card,NSPoint(x:PlannerBlockCard.width-30,y:PlannerBlockCard.headHeight+4))
        // At rest the list never shows a cut row under the header: the 3 pt under the hairline are bare at every resting
        // offset, and a scroll that ends between rows (by 1 to 27 pt) settles on one.
        func bareUnderHeader()->Bool{
            let bitmap=pixels(card)
            return (0..<3).allSatisfy{dy in stride(from:Int(PlannerBlockCard.textX)-24,to:Int(PlannerBlockCard.width)-14,by:1).allSatisfy{x in
                contrast(pixel(bitmap,card,NSPoint(x:CGFloat(x)+0.25,y:card.headerHeight+CGFloat(dy)+0.25)),background)<1.15}}
        }
        let stops=card.scrollStops
        var cut:[CGFloat]=[]
        for stop in stops where stop>0{clip.scroll(to:NSPoint(x:0,y:stop));card.scroll.reflectScrolledClipView(clip);if !bareUnderHeader(){cut.append(stop)}}
        try checks.check(name+" header: no row is cut under the header at any resting offset \(cut)",stops.count>=5 && cut.isEmpty)
        var unsettled:[CGFloat]=[]
        for between in stride(from:CGFloat(1),through:200,by:7){
            clip.scroll(to:NSPoint(x:0,y:between));card.scroll.reflectScrolledClipView(clip);card.settleScroll()
            if !stops.contains(where:{abs($0-clip.bounds.minY)<0.5}) || !bareUnderHeader(){unsettled.append(between)}
        }
        try checks.check(name+" header: a scroll that ends between rows settles on a whole row \(unsettled)",unsettled.isEmpty)
        clip.scroll(to:NSPoint(x:0,y:stops.last!));card.scroll.reflectScrolledClipView(clip)
        try checks.check(name+" header: scrolled to the end, the list also rests on a whole row and «Google · …» shows",
            abs(clip.bounds.maxY-card.body.frame.height)<0.5 && bareUnderHeader() && card.rows().last.map{clip.bounds.maxY>=$0.y+$0.height} == true)
        clip.scroll(to:NSPoint(x:0,y:stops[stops.count/2]));card.scroll.reflectScrolledClipView(clip)
        try checks.check(name+" header: scrolled, the hairline shows and the rows are clipped under it (\(visible.minY) under \(card.separatorRect.maxY), at \(clip.bounds.minY))",card.showsSeparator && clip.bounds.minY>0
            && visible.minY>=card.separatorRect.maxY-0.01 && card.separatorRect.minY>=card.headerHeight-1.01)
        let bitmap=pixels(card)
        let titleInk=(0..<Int(card.headerHeight-PlannerBlockCard.headHeight)).contains{dy in
            (Int(PlannerBlockCard.textX)..<Int(PlannerBlockCard.textX)+120).contains{x in
                contrast(pixel(bitmap,card,NSPoint(x:CGFloat(x),y:PlannerBlockCard.headHeight+CGFloat(dy))),background)>4}}
        try checks.check(name+" header: the title stays drawn in the header after scrolling",titleInk)
        try snapshot(view,root.appendingPathComponent("card-sticky-header-\(name).png"))
        // Focus: the whole row outlined in the accent; checks are checkboxes with their value.
        let row=card.checks[8]
        let before=pixels(card)
        window.makeFirstResponder(row)
        let rect=card.convert(card.focusRect!,from:card.body)
        let after=pixels(card)
        let edge=NSPoint(x:rect.minX+1,y:rect.midY),beforeColor=pixel(before,card,edge),outline=pixel(after,card,edge)
        try checks.check(name+" focus: an accent outline around the whole row, ≥ 3:1 on the card",card.focusedControl===row
            && rect.minX<row.frame.minX && rect.width>=row.frame.width && rect.minY<=card.convert(row.frame,from:card.body).minY
            && contrast(outline,beforeColor)>=3 && contrast(outline,background)>=3)
        try checks.check(name+" focus: checks are checkboxes with their value",card.checks.allSatisfy{$0.accessibilityRole() == .checkBox}
            && (card.checks[0].accessibilityValue() as? NSNumber)==1 && (card.checks[5].accessibilityValue() as? NSNumber)==0
            && card.checks[5].accessibilityLabel()=="«\(auditTitles[5])»" && (card.checks[5].accessibilityHelp() ?? "").hasPrefix("Pendiente"))
        try snapshot(view,root.appendingPathComponent("card-focused-row-\(name).png"))
        window.makeFirstResponder(view.grid)
        try checks.check(name+" focus: gone with the focus",card.focusRect==nil && card.removes[8].isHidden)
        try checks.check(name+" card audit hidden",!window.isVisible && !NSApp.isActive)
        window.close()
    }
}

/// A task dropped on the red line at 14:10 lands at 14:10 (the caller starts it now) in the preview and the drop; the
/// quarters around it (14:15, 14:30, 14:45) and other days keep the quarter.
private func nowDropChecks(_ root:URL,_ checks:Checks)throws{
    let clock=at(14+10/60.0).addingTimeInterval(30)
    let view=PlannerView(state:PlannerState(mode:.threeDays,anchor:at(0),now:clock,items:[],calendar:utc));view.frame=NSRect(x:0,y:0,width:960,height:600)
    let window=host(view);view.scroll(toHour:13)
    let grid=view.grid
    var previews:[Date]=[],dropped:[Date]=[]
    view.previewDrop={_,start,_ in previews.append(start);return PlannerDropPreview(start:start,end:start.addingTimeInterval(3600),action:start==at(14+10/60.0) ? "Empezar ahora":"Planificar")}
    view.onDropTask={_,start in dropped.append(start)}
    let pasteboard=NSPasteboard(name:NSPasteboard.Name("planner-now-drop-\(ProcessInfo.processInfo.processIdentifier)"))
    pasteboard.clearContents();pasteboard.writeObjects([PlannerPasteboard.item(taskID:"todoist:7")])
    let line=grid.geometry.y(clock,day:0)
    func point(_ y:CGFloat,day:Int=0)->NSPoint{NSPoint(x:grid.geometry.columnX(day)+grid.geometry.columnWidth*0.6,y:y)}
    grid.showDrop(at:point(line),taskID:"todoist:7")
    try checks.check("now drop: on the line at 14:10 the preview says now (14:10), not 14:15",grid.dropTime==at(14+10/60.0) && previews.last==at(14+10/60.0)
        && grid.dropPreview?.action=="Empezar ahora")
    try snapshot(view,root.appendingPathComponent("now-drop-preview.png"))
    try checks.check("now drop: dropped there, the caller gets 14:10",grid.acceptDrop(pasteboard,at:point(line)) && dropped.last==at(14+10/60.0))
    // The nearer target wins: 2.5 pt above the line (14:08) is still now; 2.5 pt below (14:13) is nearer 14:15.
    try checks.check("now drop: off the line, the nearer of the line and the quarter wins",grid.geometry.dropTime(at:point(line-2.5))?.date==at(14+10/60.0)
        && grid.geometry.dropTime(at:point(line+2.5))?.date==at(14.25))
    for quarter in [14.25,14.5,14.75]{
        let y=grid.geometry.y(hour:quarter)
        grid.showDrop(at:point(y),taskID:"todoist:7")
        try checks.check("now drop: \(quarter) keeps its quarter in the preview and the drop",grid.dropTime==at(quarter) && previews.last==at(quarter)
            && grid.acceptDrop(pasteboard,at:point(y)) && dropped.last==at(quarter))
    }
    try checks.check("now drop: the same height on tomorrow's column keeps the quarter",grid.geometry.dropTime(at:point(line,day:1))?.date==at(14.25,day:1))
    pasteboard.releaseGlobally()
    window.close()
}

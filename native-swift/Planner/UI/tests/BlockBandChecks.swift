import AppKit
@testable import PlannerUI

/// A block's tasks as bands inside it, the compact start control (click starts, drag moves) and the drafts that add
/// a task to a block instead of an overlapping event.
func blockBandChecks(_ root:URL,_ checks:Checks)throws{
    let parts=[PlannerBlockPart(id:"t1",title:"Práctica 4 de Danza: música, luces y el informe final de la práctica",active:true),
               PlannerBlockPart(id:"t2",title:"Revisar presupuesto",done:true),
               PlannerBlockPart(id:"t3",title:"Llamar al gestor")]
    var focus=PlannerItem(id:"focus",kind:.block,title:"Bloque de foco de la tarde",start:at(15),end:at(17),depth:.deep,editable:true,subtitle:"Práctica 4 de Danza · Revisar presupuesto · Llamar al gestor")
    focus.parts=parts
    // An hour, where its hours leave no room for a task.
    var tight=PlannerItem(id:"tight",kind:.block,title:"Correo",start:at(18),end:at(19),depth:.shallow,editable:true)
    tight.parts=parts
    // An hour and a half with five: those that fit, and «+N».
    var market=PlannerItem(id:"market",kind:.block,title:"Preparar la feria",start:at(11),end:at(12.5),depth:.deep,editable:true)
    market.parts=(0..<5).map{PlannerBlockPart(id:"c\($0)",title:"Página \($0+1) del catálogo")}
    var short=PlannerItem(id:"short",kind:.block,title:"Repaso corto",start:at(19.5),end:at(20),depth:.deep,editable:true,subtitle:"Llamar al gestor")
    short.parts=[parts[2]]
    let empty=PlannerItem(id:"empty",kind:.block,title:"Bloque sin tareas",start:at(9),end:at(10.5),depth:.deep,editable:true)
    let items=[focus,tight,market,short,empty]

    // Bands stay inside their block in Día and 3 días, wide and narrow, light and dark.
    for (mode,width) in [(PlannerMode.day,CGFloat(1440)),(.threeDays,1440),(.day,560),(.threeDays,560)]{ for dark in [true]{
        let view=PlannerView(state:state(mode,items:items));view.frame=NSRect(x:0,y:0,width:width,height:900)
        let window=host(view,dark:dark);view.scroll(toHour:14)
        let name="\(dark ? "dark":"light")-\(mode == .day ? "day":"3days")-\(Int(width)) bands"
        var inside=true
        for id in ["focus","market"]{
            let item=view.grid.itemViews[id]!,inner=item.bounds
            guard let layout=item.bandLayout else{inside=false;continue}
            inside=inside && inner.contains(layout.area) && layout.bands.bands.allSatisfy{inner.contains($0.rect) && layout.area.contains($0.rect)}
                && (layout.bands.moreRect.map{inner.contains($0)} ?? true)
                && layout.subTop.map{$0+PlannerText.subLine<=layout.area.minY} ?? true
            // Rows follow the task order, one height (25 px, or 17 px when tight), stacked from the top with no fillers.
            let rects=layout.bands.bands.map(\.rect),compact=layout.bands.rowHeight==PlannerBands.compactRow
            let gap=compact ? PlannerBands.compactGap:PlannerBands.gap
            inside=inside && zip(rects,rects.dropFirst()).allSatisfy{abs($1.minY-$0.maxY-gap)<0.01}
                && rects.allSatisfy{$0.height==layout.bands.rowHeight} && rects.first.map{$0.minY==layout.area.minY} ?? false
        }
        try checks.check(name+": inside the block, in order, without overlap",inside)
        let focusLayout=view.grid.itemViews["focus"]!.bandLayout!,low=view.grid.itemViews["tight"]!
        try checks.check(name+": a 2 h block shows its three tasks; one of an hour says when it is before any of them: \(low.lines.map(\.text))",
            focusLayout.bands.bands.count==3 && focusLayout.bands.more==0 && (low.narrow || low.bandLayout==nil && low.lines.last?.text=="18:00 – 19:00 · 3 tareas"))
        let many=view.grid.itemViews["market"]!.bandLayout!.bands
        try checks.check(name+": with more tasks than room, those that fit and «+N»: \(many.bands.count) +\(many.more)",many.bands.count>=1 && many.more>0 && many.bands.count+many.more==5)
        try checks.check(name+": a short block or one without tasks keeps its plain lines",
            view.grid.itemViews["short"]!.bandLayout==nil && view.grid.itemViews["empty"]!.bandLayout==nil)
        try snapshot(view,root.appendingPathComponent("\(dark ? "dark":"light")-\(mode == .day ? "day":"3days")-\(Int(width))-block-bands.png"))
        try checks.check(name+" hidden",!window.isVisible && !NSApp.isActive)
    }}

    // One height for every row: a row is its title, nothing else.
    let even=PlannerBands.layout(parts,in:NSRect(x:0,y:0,width:200,height:200),blockMinutes:120)
    try checks.check("rows have one compact height from the top, whatever their minutes",
        even.bands.count==3 && even.bands.allSatisfy{$0.rect.height==PlannerBands.row} && even.bands[0].rect.minY==0 && even.more==0)
    let withDraft=PlannerBands.layout(parts,in:NSRect(x:0,y:0,width:200,height:70),blockMinutes:60,draft:true)
    try checks.check("the draft keeps a row at the end of the list; the rows before it give way to «+N»",
        withDraft.draftRect.map{$0.maxY<=70 && $0.height==PlannerBands.row} == true && withDraft.bands.count==1 && withDraft.more==2
        && withDraft.moreRect.map{$0.minY>=withDraft.bands[0].rect.maxY && $0.maxY<=withDraft.draftRect!.minY} == true)
    let crowded=PlannerBands.layout(parts,in:NSRect(x:0,y:0,width:200,height:44),blockMinutes:45)
    try checks.check("what does not fit becomes «+N» under the bands that stay",
        crowded.bands.count==1 && crowded.more==2 && crowded.moreRect.map{$0.maxY<=44 && $0.minY>=crowded.bands[0].rect.maxY} == true)
    let cramped=PlannerBands.layout(parts,in:NSRect(x:0,y:0,width:200,height:27),blockMinutes:60)
    try checks.check("with no room for the «+N» line, the first band stays and carries «+N»",
        cramped.bands.count==1 && cramped.more==2 && cramped.moreRect==nil && cramped.bands[0].rect.maxY<=27)

    let view=PlannerView(state:state(.day,items:items));view.frame=NSRect(x:0,y:0,width:1440,height:900)
    let window=host(view);view.scroll(toHour:14)
    var started:[String]=[],changed:[(String,Date,Date)]=[],created:[(Date,Date)]=[],tasks:[(String,String,Int)]=[]
    view.onStart={started.append($0)};view.onChangeBlock={changed.append(($0,$1,$2))}
    view.onCreateBlock={a,b,_,_ in created.append((a,b))};view.onCreateTaskInBlock={tasks.append(($0,$1,$2))}
    let grid=view.grid,block=grid.itemViews["focus"]!
    try checks.check("each row's help tag is its title, «✓» when done; the block's lists them",
        PlannerBands.help(parts[1])=="✓ Revisar presupuesto" && PlannerBands.help(parts[0])==parts[0].title
        && parts.allSatisfy{(block.toolTip ?? "").contains(PlannerBands.help($0))} && !(block.toolTip ?? "").contains("de atención"))
    try checks.check("a block that has not started has no figure",PlannerText.figure(focus,now:now)==nil)
    var running=focus;running.active=true;running.realMinutes=58
    try checks.check("a running block's line is its plain figure «En curso · 58 min de 2 h»",
        PlannerText.figure(running,now:now)=="58 min de 2 h" && PlannerText.sub({var r=running;r.subtitle=nil;return r}(),now:now,calendar:utc).text=="En curso · 58 min de 2 h")

    // One start control for a block with three tasks: round, top-right, clear of the title and the bands.
    func center(_ id:String)->NSPoint{let f=grid.itemViews[id]!.frame;return NSPoint(x:f.midX,y:f.minY+min(40,f.height/2))}
    grid.hover(at:center("focus"))
    let play=block.play!
    let buttons=block.subviews.filter{$0 is PlannerStartButton}
    try checks.check("one start control for a block with three tasks",buttons.count==1 && buttons[0]===play && !play.isHidden)
    try checks.check("the control sits beside the block's hours, clear of its title and its rows, «Empezar bloque»",
        play.frame.width>=24 && play.frame.height>=24 && play.frame.maxX<=block.bounds.width-4 && play.frame.minX>=block.textInset+block.titleWidth-0.5
        && play.frame.minY+play.discRect.maxY<=block.bandLayout!.area.minY+1 && play.toolTip==PlannerStartButton.startLabel && !play.running)

    // A click on the control starts the block; a press that drags moves it (even from the top, where a resize would start).
    play.mouseDown(with:mouse(.leftMouseDown,play,NSPoint(x:12,y:12)));play.mouseUp(with:mouse(.leftMouseUp,play,NSPoint(x:12,y:12)))
    try checks.check("a click on the control starts the block",started==["focus"] && changed.isEmpty)
    // The pointer's path in window coordinates, fixed before the block (and its control) starts moving under it.
    let hour=grid.geometry.hourHeight,path=[NSPoint(x:12,y:2),NSPoint(x:13,y:4),NSPoint(x:12,y:32),NSPoint(x:12,y:2+hour)]
    let events=zip([NSEvent.EventType.leftMouseDown,.leftMouseDragged,.leftMouseDragged,.leftMouseDragged],path).map{mouse($0,play,$1)}
    let release=mouse(.leftMouseUp,play,path[3])
    // Round 4: the caller folds its notice of the last change when the next drag starts, once.
    var gestures=0;view.onGestureBegan={gestures+=1}
    play.mouseDown(with:events[0]);play.mouseDragged(with:events[1])
    try checks.check("under 4 px the press stays the control's",grid.gesture==nil && !play.handedOff)
    try checks.check("a press that has not moved yet folds nothing and shows no grip",gestures==0 && !block.grip)
    play.mouseDragged(with:events[2])
    let moving={if case .move(let id,_,_,_)? = grid.gesture{return id=="focus"};return false}()
    try checks.check("once the drag starts the previous notice folds and the moving block shows its grip",
        gestures==1 && grid.itemViews["focus"]!.grip && grid.gripID=="focus")
    try snapshot(view,root.appendingPathComponent("light-day-drag-by-control.png"))
    play.mouseDragged(with:events[3])
    try checks.check("a drag that begins on the control hands the gesture to the grid's move",moving && play.handedOff && gestures==1)
    play.mouseUp(with:release)
    try checks.check("dragging by the control moves the block, without starting it",
        started==["focus"] && changed.count==1 && changed[0].0=="focus" && changed[0].1==at(16) && changed[0].2==at(18))
    try checks.check("on mouse up the grip goes (the block stays selected)",
        grid.itemViews.values.allSatisfy{!$0.grip} && grid.gripID==nil && grid.itemViews["focus"]!.selected)
    try snapshot(view,root.appendingPathComponent("light-day-drag-by-control-2-after.png"))
    var moved=view.state;moved.items[0].start=at(15);moved.items[0].end=at(17);view.update(moved)

    // Creating inside a block adds a task to it, never an overlapping event.
    let frame=grid.itemViews["focus"]!.frame,margin=frame.maxX+8
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:margin,y:grid.geometry.y(hour:15.5))))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:margin,y:grid.geometry.y(hour:16.25))))
    let dragged=grid.itemViews["focus"]!
    try checks.check("while dragged, the new task is a row of the block's list, not a card over its rows",
        dragged.draft==PlannerItemView.Draft(minutes:45,editing:false) && dragged.bandLayout?.bands.draftRect != nil
        && dragged.draftParts(hint:PlannerDraftHint.inlineWidth)?.minutes==nil
        && dragged.bandLayout!.bands.bands.allSatisfy{!$0.rect.intersects(dragged.bandLayout!.bands.draftRect!)})
    try snapshot(view,root.appendingPathComponent("light-day-task-draft-drag.png"))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:margin,y:grid.geometry.y(hour:16.25))))
    try checks.check("a drag that starts at a block's hours drafts a task in it",
        grid.draftBlock=="focus" && grid.draft?.start==at(15.5) && grid.draft?.end==at(16.25) && grid.draftHint.text==PlannerDraftHint.task
        && frame.contains(grid.draftRect(day:0,at(15.5),at(16.25))))
    try checks.check("the draft is a row of the block's list: inside the block, under its rows, never over them; field and hint inside it",
        draftRowFits(grid,"focus"))
    try checks.check("the task draft's field says «Nueva tarea» in the rows' font",grid.draftField.placeholderString=="Nueva tarea" && grid.draftField.font==PlannerText.bandFont)
    // P6: the three rows stay (tighter) while the draft joins them; none gives way to «+N».
    try checks.check("with the draft open the block still draws its three rows, tightened",
        grid.itemViews["focus"]!.bandLayout.map{$0.bands.bands.count==3 && $0.bands.more==0} == true)
    try snapshot(view,root.appendingPathComponent("light-day-task-draft.png"))
    grid.draftTitle="Preparar la memoria";grid.commitDraft(more:false)
    try checks.check("↵ adds the task with the dragged minutes, and creates no event",
        tasks.count==1 && tasks[0]==("focus","Preparar la memoria",45) && created.isEmpty && grid.draft==nil && grid.draftBlock==nil)
    let body=NSPoint(x:frame.midX,y:grid.geometry.y(hour:16.1))
    grid.mouseDown(with:mouse(.leftMouseDown,grid,body));grid.mouseUp(with:mouse(.leftMouseUp,grid,body))
    grid.mouseDown(with:mouse(.leftMouseDown,grid,body,clicks:2));grid.mouseUp(with:mouse(.leftMouseUp,grid,body,clicks:2))
    try checks.check("a double click on a block drafts half an hour of task inside it",
        grid.draftBlock=="focus" && grid.draft?.start==at(16) && grid.draft?.end==at(16.5) && created.isEmpty && changed.count==1)
    grid.cancel()
    try checks.check("esc drops the task draft",grid.draft==nil && grid.draftBlock==nil && tasks.count==1)
    let free=frame.midX
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:free,y:grid.geometry.y(hour:13.75))))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:free,y:grid.geometry.y(hour:16))))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:free,y:grid.geometry.y(hour:16))))
    try checks.check("a drag from free time stops at the block it runs into",grid.draftBlock==nil && grid.draft?.start==at(13.75) && grid.draft?.end==at(15))
    grid.cancel()
    try checks.check("block drafts hidden",!window.isVisible && !NSApp.isActive)
    window.close()
    try nowChecks(root,checks,items:items)
    try draftMatrix(root,checks,parts:parts)
    try finishedChecks(root,checks,parts:parts)
    try resizeChecks(root,checks,parts:parts)
    try shortBlockChecks(root,checks)
}

/// The draft of `id`'s new task: one row in the block, clear of every other row, the «+N» line and the title, with its
/// field and (when shown) its hint inside it.
func draftRowFits(_ grid:PlannerGrid,_ id:String)->Bool{
    guard let view=grid.itemViews[id],let row=view.draftRow else{return false}
    let inner=view.bounds.insetBy(dx:view.border,dy:view.border)
    let others=(view.bandLayout?.bands.bands.map(\.rect) ?? [])+[view.bandLayout?.bands.moreRect].compactMap{$0}
    let rowInGrid=view.convert(row,to:grid)
    return inner.contains(row) && others.allSatisfy{!$0.intersects(row)} && grid.draftRect(day:0,grid.draft!.start,grid.draft!.end)==rowInGrid
        && rowInGrid.contains(grid.draftField.frame) && (grid.draftHint.isHidden || rowInGrid.contains(grid.draftHint.frame))
        && !grid.draftField.isHidden && grid.draftHint.inline
}

/// Now is «15:20» in the hours' room, bold, and the hour label it would touch gives way. Its line crosses free time only:
/// inside a box the box itself (its level) tells the hour.
func nowChecks(_ root:URL,_ checks:Checks,items:[PlannerItem])throws{
    var s=state(.day,items:items);s.now=at(14+5/60.0)
    let view=PlannerView(state:s);view.frame=NSRect(x:0,y:0,width:1068,height:820)
    let window=host(view),grid=view.grid,close=grid.hourLabels.map(\.hour)
    try checks.check("at 14:05 the 14:00 label gives way to the time; 12:00 and 16:00 stay, odd hours only show while placing",
        grid.nowLabel?.text=="14:05" && !close.contains(14) && close.contains(12) && close.contains(16) && !close.contains(13)
        && grid.hourLabels.allSatisfy{!$0.rect.intersects(grid.nowLabel!.rect)})
    try checks.check("over free time the now line crosses the day",grid.nowLine.map{$0.width>=grid.geometry.itemSpan(0).width && abs($0.midY-grid.geometry.y(hour:14+5/60.0))<0.1} == true)
    s.now=at(15+20/60.0);view.update(s)
    try checks.check("inside a block there is no line over its text, and the time stays",grid.nowLine==nil && grid.nowLabel?.text=="15:20")
    window.close()
}

/// A task typed into a 2 h block with tasks and into a 30-min block, in Día 1440 and 3 días 560, light and dark: the
/// draft is a row inside the block, never over its rows; the hint sits in it or is left out.
func draftMatrix(_ root:URL,_ checks:Checks,parts:[PlannerBlockPart])throws{
    var focus=PlannerItem(id:"focus",kind:.block,title:"Bloque de foco de la tarde",start:at(15),end:at(17),depth:.deep,editable:true)
    focus.parts=parts
    var half=PlannerItem(id:"half",kind:.block,title:"Llamada",start:at(18),end:at(18.5),depth:.shallow,editable:true)
    half.parts=[parts[2]]
    for (mode,width) in [(PlannerMode.day,CGFloat(1440)),(.threeDays,900)]{ for dark in [true]{ for id in ["focus","half"]{
        let view=PlannerView(state:state(mode,items:[focus,half]));view.frame=NSRect(x:0,y:0,width:width,height:900)
        let window=host(view,dark:dark);view.scroll(toHour:14)
        let grid=view.grid,box=grid.itemViews[id]!.frame
        let point=NSPoint(x:box.minX+min(40,box.width/3),y:box.minY+box.height*0.6)
        grid.mouseDown(with:mouse(.leftMouseDown,grid,point));grid.mouseUp(with:mouse(.leftMouseUp,grid,point))
        grid.mouseDown(with:mouse(.leftMouseDown,grid,point,clicks:2));grid.mouseUp(with:mouse(.leftMouseUp,grid,point,clicks:2))
        let name="\(dark ? "dark":"light")-\(mode == .day ? "day":"3days")-\(Int(width))-task-draft-\(id == "focus" ? "2h":"30min")"
        try checks.check(name+": a double click drafts a task in the block",grid.draftBlock==id)
        try checks.check(name+": the draft row stays inside the block, under its rows, field and hint inside it",draftRowFits(grid,id))
        try checks.check(name+": no start control over the draft",grid.itemViews[id]!.play!.isHidden)
        if mode == .day && id == "focus"{ try checks.check(name+": a wide block keeps the hint in the row",!grid.draftHint.isHidden) }
        let boxView=grid.itemViews[id]!
        if id == "focus"{
            try checks.check(name+": the three rows stay drawn (tightened) beside the draft",
                boxView.bandLayout.map{$0.bands.bands.count==3 && $0.bands.more==0} == true)
        }else if boxView.placement.short, let row=boxView.draftRow{
            try checks.check(name+": a one-row block takes the task beside its title, never over it",
                row.minX>=boxView.textInset+min(40,boxView.draftTitleRoom) && row.minY<PlannerText.titleLine)
        }
        try checks.check(name+": the field says «Nueva tarea»",grid.draftField.placeholderString=="Nueva tarea")
        try snapshot(view,root.appendingPathComponent(name+".png"))
        grid.cancel();window.close()
    }}}
}

/// A block with tasks resized from its bottom edge: mid-drag the rows stay at the top in one height and inside the
/// box; on release the block keeps its new end.
func resizeChecks(_ root:URL,_ checks:Checks,parts:[PlannerBlockPart])throws{
    var focus=PlannerItem(id:"focus",kind:.block,title:"Bloque de foco de la tarde",start:at(15),end:at(17),depth:.deep,editable:true)
    focus.parts=parts
    let view=PlannerView(state:state(.day,items:[focus]));view.frame=NSRect(x:0,y:0,width:1440,height:900)
    let window=host(view);view.scroll(toHour:14)
    var changed:[(String,Date,Date)]=[];view.onChangeBlock={changed.append(($0,$1,$2))}
    let grid=view.grid,box=grid.itemViews["focus"]!.frame,edge=NSPoint(x:box.midX,y:box.maxY-2)
    try checks.check("the bottom edge of a block with tasks resizes it",grid.edge(at:edge)==false)
    let before=grid.itemViews["focus"]!.bandLayout!.bands
    grid.mouseDown(with:mouse(.leftMouseDown,grid,edge))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:edge.x,y:edge.y+30)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:edge.x,y:edge.y+grid.geometry.hourHeight)))
    let middle=grid.itemViews["focus"]!,layout=middle.bandLayout!
    try checks.check("mid-resize a 3-row 2 h block grows and its rows stay at the top, one height, inside the box",
        middle.frame.height>box.height+40 && before.bands.count==3 && layout.bands.bands.count==3
        && layout.bands.bands.allSatisfy{middle.bounds.contains($0.rect) && $0.rect.height==layout.bands.rowHeight} && layout.bands.bands[0].rect.minY==layout.area.minY)
    try snapshot(view,root.appendingPathComponent("light-day-1440-resize-middle.png"))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:edge.x,y:edge.y+grid.geometry.hourHeight)))
    try checks.check("on release the block keeps its new end (18:00)",changed.count==1 && changed[0].0=="focus" && changed[0].2==at(18))
    try snapshot(view,root.appendingPathComponent("light-day-1440-resize-after.png"))
    window.close()
}

/// A 15-min block: its ▶ shows on hover right of the title's room, never over it, and the rest of the box still moves it.
func shortBlockChecks(_ root:URL,_ checks:Checks)throws{
    let quick=PlannerItem(id:"quick",kind:.block,title:"Responder a Marta",start:at(14),end:at(14.25),depth:.shallow,editable:true)
    for mode in [PlannerMode.threeDays,.day]{
        let view=PlannerView(state:state(mode,items:[quick]));view.frame=NSRect(x:0,y:0,width:900,height:700)
        let window=host(view),grid=view.grid,item=grid.itemViews["quick"]!,play=item.play!
        try checks.check("\(mode) 15 min: no ▶ at rest before its hour",play.isHidden)
        grid.hover(id:"quick")
        try checks.check("\(mode) 15 min: hovered, ▶ sits right of the title's room, inside the box",
            !play.isHidden && play.frame.minX>=item.textInset+item.titleWidth-0.5 && item.bounds.contains(play.convert(play.discRect,to:item)))
        let body=item.convert(NSPoint(x:20,y:item.bounds.midY),to:grid)
        try checks.check("\(mode) 15 min: the body stays grabbable",!(window.contentView!.hitTest(grid.convert(body,to:nil)) is PlannerStartButton))
        window.close()
    }
}

/// A finished block (un bloque = una sesión) is its worked time, never ▶ again. While its hours last, hovering it offers
/// ↻ «Reanudar bloque».
func finishedChecks(_ root:URL,_ checks:Checks,parts:[PlannerBlockPart])throws{
    var done=parts;done[0].active=false
    var block=PlannerItem(id:"focus",kind:.block,title:"Bloque de foco de la tarde",start:at(15),end:at(17),depth:.deep,editable:true)
    block.parts=done;block.finished=true;block.resumable=true;block.session=span(15,15+58/60.0);block.realMinutes=58
    var calm=PlannerItem(id:"calm",kind:.block,title:"Correo y avisos",start:at(10),end:at(11.5),depth:.shallow,editable:true)
    calm.parts=[PlannerBlockPart(id:"c1",title:"Correo"),PlannerBlockPart(id:"c2",title:"Avisos")]
    calm.finished=true;calm.session=span(10,11);calm.realMinutes=50
    try checks.check("a finished block's line is its plain figure «Terminado · 58 min de 2 h»",
        PlannerText.sub(block,now:now,calendar:utc).text=="Terminado · 58 min de 2 h"
        && PlannerText.sub(calm,now:now,calendar:utc).text=="Terminado · 50 min de 1 h 30")
    for dark in [true]{
        let view=PlannerView(state:state(.day,items:[block,calm]));view.frame=NSRect(x:0,y:0,width:1440,height:900)
        let window=host(view,dark:dark);view.scroll(toHour:9.5)
        let name=dark ? "dark":"light",grid=view.grid
        var started:[String]=[],resumed:[String]=[],finished:[String]=[]
        view.onStart={started.append($0)};view.onResume={resumed.append($0)};view.onFinish={finished.append($0)}
        for id in ["focus","calm"]{
            let item=grid.itemViews[id]!
            try checks.check(name+" \(id): a finished block offers no control at rest and nothing starts it again",item.play!.isHidden && !item.startable && item.look == .done)
        }
        try snapshot(view,root.appendingPathComponent("\(name)-day-1440-block-finished.png"))
        grid.hover(id:"calm")
        let calmPlay=grid.itemViews["calm"]!.play!
        try checks.check(name+" a finished block whose hours ended offers nothing on hover but its tasks",
            calmPlay.isHidden && grid.itemViews["calm"]!.accessibilityCustomActions()?.map(\.name)==["Completar Correo","Completar Avisos"])
        // Its press is a click: it opens (selects) the block, never resumes or starts it.
        try checks.check(name+" VoiceOver's press on a finished block opens it, never resumes or starts it",
            grid.itemViews["calm"]!.accessibilityPerformPress() && view.selectedID=="calm" && resumed.isEmpty && started.isEmpty && finished.isEmpty)
        grid.select(nil)
        grid.hover(id:"focus")
        let item=grid.itemViews["focus"]!,play=item.play!
        try checks.check(name+" hovering a finished block that can go on shows ↻ «Reanudar bloque»",
            play.mode == .resume && play.toolTip==PlannerStartButton.resumeLabel && !play.isHidden
            && item.accessibilityCustomActions()?.first?.name==PlannerStartButton.resumeLabel)
        try snapshot(view,root.appendingPathComponent("\(name)-day-1440-block-finished-resume-hover.png"))
        play.mouseDown(with:mouse(.leftMouseDown,play,NSPoint(x:12,y:12)));play.mouseUp(with:mouse(.leftMouseUp,play,NSPoint(x:12,y:12)))
        try checks.check(name+" a click on ↻ resumes the block (never a new start)",resumed==["focus"] && started.isEmpty && finished.isEmpty)
        try checks.check(name+" finished hidden",!window.isVisible && !NSApp.isActive)
        window.close()
    }
}

func render(_ view:NSView)->NSBitmapImageRep{
    view.layoutSubtreeIfNeeded()
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(view.bounds.width*2),pixelsHigh:Int(view.bounds.height*2),
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    bitmap.size=view.bounds.size;view.cacheDisplay(in:view.bounds,to:bitmap)
    return bitmap
}
func pixel(_ bitmap:NSBitmapImageRep,_ point:NSPoint)->NSColor{bitmap.colorAt(x:Int(point.x*2),y:Int(point.y*2))!.usingColorSpace(.sRGB)!}
func same(_ a:NSColor,_ b:NSColor,_ tolerance:CGFloat=0.08)->Bool{
    let x=a.usingColorSpace(.sRGB)!,y=b.usingColorSpace(.sRGB)!
    return abs(x.redComponent-y.redComponent)<tolerance && abs(x.greenComponent-y.greenComponent)<tolerance && abs(x.blueComponent-y.blueComponent)<tolerance
}
func hue(_ color:NSColor)->CGFloat{color.usingColorSpace(.sRGB)!.hueComponent}

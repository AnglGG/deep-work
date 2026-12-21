import AppKit
@testable import PlannerUI

/// A block's tasks as bands inside it, the compact start control (click starts, drag moves) and the drafts that add
/// a task to a block instead of an overlapping event.
func blockBandChecks(_ root:URL,_ checks:Checks)throws{
    let parts=[PlannerBlockPart(id:"t1",title:"Práctica 4 de Redes: subredes, VLAN y el informe final de la práctica",active:true),
               PlannerBlockPart(id:"t2",title:"Revisar presupuesto",done:true),
               PlannerBlockPart(id:"t3",title:"Llamar al gestor")]
    var focus=PlannerItem(id:"focus",kind:.block,title:"Bloque de foco de la tarde",start:at(15),end:at(17),depth:.deep,editable:true,subtitle:"Práctica 4 de Redes · Revisar presupuesto · Llamar al gestor")
    focus.parts=parts
    // An hour for three tasks: the bands that fit and «+N».
    var tight=PlannerItem(id:"tight",kind:.block,title:"Correo",start:at(18),end:at(19),depth:.shallow,editable:true)
    tight.parts=parts
    var short=PlannerItem(id:"short",kind:.block,title:"Repaso corto",start:at(19.5),end:at(20),depth:.deep,editable:true,subtitle:"Llamar al gestor")
    short.parts=[parts[2]]
    let empty=PlannerItem(id:"empty",kind:.block,title:"Bloque sin tareas",start:at(9),end:at(10.5),depth:.deep,editable:true)
    let items=[focus,tight,short,empty]

    // Bands stay inside their block in Día and 3 días, wide and narrow, light and dark.
    for (mode,width) in [(PlannerMode.day,CGFloat(1440)),(.threeDays,1440),(.day,560),(.threeDays,560)]{ for dark in [false,true]{
        let view=PlannerView(state:state(mode,items:items));view.frame=NSRect(x:0,y:0,width:width,height:900)
        let window=host(view,dark:dark);view.scroll(toHour:14)
        let name="\(dark ? "dark":"light")-\(mode == .day ? "day":"3days")-\(Int(width)) bands"
        var inside=true
        for id in ["focus","tight"]{
            let item=view.grid.itemViews[id]!,inner=item.bounds.insetBy(dx:item.border,dy:item.border)
            guard let layout=item.bandLayout else{inside=false;continue}
            inside=inside && inner.contains(layout.area) && layout.bands.bands.allSatisfy{inner.contains($0.rect) && layout.area.contains($0.rect)}
                && (layout.bands.moreRect.map{inner.contains($0)} ?? true)
                && layout.subTop.map{$0+PlannerText.subLine<=layout.area.minY} ?? true
            // Rows follow the task order, one height (22 px, or 17 px when tight), stacked from the top with no fillers.
            let rects=layout.bands.bands.map(\.rect),compact=layout.bands.rowHeight==PlannerBands.compactRow
            let gap=compact ? PlannerBands.compactGap:PlannerBands.gap
            inside=inside && zip(rects,rects.dropFirst()).allSatisfy{abs($1.minY-$0.maxY-gap)<0.01}
                && rects.allSatisfy{$0.height==layout.bands.rowHeight} && rects.first.map{$0.minY==layout.area.minY} ?? false
        }
        try checks.check(name+": inside the block, in order, without overlap",inside)
        let focusLayout=view.grid.itemViews["focus"]!.bandLayout!,tightLayout=view.grid.itemViews["tight"]!.bandLayout!
        try checks.check(name+": a 2 h block shows its three tasks; one hour shows what fits and «+N»",
            focusLayout.bands.bands.count==3 && focusLayout.bands.more==0 && tightLayout.bands.more>0 && tightLayout.bands.bands.count>=1
            && tightLayout.bands.bands.count+tightLayout.bands.more==3)
        // Round 4: an hour for three tasks takes 17 px rows (no summary line, title 3 px from the outline) before «+N»;
        // two rows fit and the second carries «+1». Three 17 px rows need 57 px, more than the 59 px box leaves under its title.
        let area=tightLayout.area
        try checks.check(name+": a 1 h block with three tasks shows two 17 px rows and «+1» on the last (\(tightLayout.bands.bands.count) rows, \(Int(area.height)) px for rows)",
            tightLayout.bands.rowHeight==PlannerBands.compactRow && tightLayout.subTop==nil && tightLayout.bands.bands.count==2 && tightLayout.bands.more==1
            && tightLayout.bands.moreRect==nil && PlannerBands.height(3,row:PlannerBands.compactRow,gap:PlannerBands.compactGap)>area.height
            && PlannerBands.height(2,row:PlannerBands.compactRow,gap:PlannerBands.compactGap)<=area.height
            && tightLayout.titleTop==view.grid.itemViews["tight"]!.border+3)
        // P5: the disc is pinned to each block's top-right padding (6 px in from its edge), whatever its width.
        try checks.check(name+": the disc sits in the block's top-right padding",["focus","tight","short","empty"].allSatisfy{discPinned(view.grid.itemViews[$0]!)})
        // P3: no block runs here, so no row is marked active even when its task is the active one (no tick, no ring).
        try checks.check(name+": no active marker in a block whose session is not running",["focus","tight"].allSatisfy{!tickDrawn(view,view.grid.itemViews[$0]!,row:0,dark:dark)})
        try checks.check(name+": a short block or one without tasks keeps its plain lines",
            view.grid.itemViews["short"]!.bandLayout==nil && view.grid.itemViews["empty"]!.bandLayout==nil)
        try snapshot(view,root.appendingPathComponent("\(dark ? "dark":"light")-\(mode == .day ? "day":"3days")-\(Int(width))-block-bands.png"))
        try checks.check(name+" hidden",!window.isVisible && !NSApp.isActive)
    }}

    // One height for every row: a row is its title, nothing else.
    let even=PlannerBands.layout(parts,in:NSRect(x:0,y:0,width:200,height:200),blockMinutes:120)
    try checks.check("rows have one compact height from the top, whatever their minutes",
        even.bands.count==3 && even.bands.allSatisfy{$0.rect.height==PlannerBands.row} && even.bands[0].rect.minY==0 && even.more==0)
    let withDraft=PlannerBands.layout(parts,in:NSRect(x:0,y:0,width:200,height:64),blockMinutes:60,draft:true)
    try checks.check("the draft keeps a row at the end of the list; the rows before it give way to «+N»",
        withDraft.draftRect.map{$0.maxY<=64 && $0.height==PlannerBands.row} == true && withDraft.bands.count==1 && withDraft.more==2
        && withDraft.moreRect.map{$0.minY>=withDraft.bands[0].rect.maxY && $0.maxY<=withDraft.draftRect!.minY} == true)
    let crowded=PlannerBands.layout(parts,in:NSRect(x:0,y:0,width:200,height:40),blockMinutes:45)
    try checks.check("what does not fit becomes «+N» under the bands that stay",
        crowded.bands.count==1 && crowded.more==2 && crowded.moreRect.map{$0.maxY<=40 && $0.minY>=crowded.bands[0].rect.maxY} == true)
    let cramped=PlannerBands.layout(parts,in:NSRect(x:0,y:0,width:200,height:27),blockMinutes:60)
    try checks.check("with no room for the «+N» line, the first band stays and carries «+N»",
        cramped.bands.count==1 && cramped.more==2 && cramped.moreRect==nil && cramped.bands[0].rect.maxY<=27)

    // Distraction is the red token, in light and dark (the activity strip and the focus line; task rows carry none).
    for (name,appearance) in [("light",NSAppearance(named:.aqua)!),("dark",NSAppearance(named:.darkAqua)!)]{
        var red=false,readable=false,distinct=false
        appearance.performAsCurrentDrawingAppearance{
            let p=PlannerPalette(),c=p.distraction.usingColorSpace(.sRGB)!,error=Theme.error.usingColorSpace(.sRGB)!
            red=c==error && c.redComponent>0.6 && c.greenComponent<0.45 && c.blueComponent<0.45
            readable=contrast(p.distraction,p.background)>=4.5 && contrast(p.distraction,p.today)>=4.5 && contrast(p.distraction,over(p.distractionGround,p.background))>=4.5
            distinct=hue(p.distraction)<0.03 || hue(p.distraction)>0.95
            distinct=distinct && abs(hue(p.distraction)-hue(p.outline(.shallow)))>0.05
        }
        try checks.check(name+" distraction is the red error token, not the «Superficial» hue",red && distinct)
        try checks.check(name+" distraction text 4.5:1 on the surface, today and its own ground",readable)
    }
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
    let disc=play.discRect.offsetBy(dx:play.frame.minX,dy:play.frame.minY)
    try checks.check("the control is a 20 px disc in the block's top-right padding, never on the title or the bands, «Empezar bloque»",
        play.frame.width==24 && play.frame.height==24 && disc.width==20 && disc.height==20 && discPinned(block)
        && play.frame.minX>=block.border+11+block.textWidth-block.controlReserve && disc.maxY<=block.bandLayout!.area.minY
        && play.toolTip==PlannerStartButton.startLabel && !play.running)
    for (name,appearance) in [("light",NSAppearance(named:.aqua)!),("dark",NSAppearance(named:.darkAqua)!)]{
        var ratio=0.0
        appearance.performAsCurrentDrawingAppearance{let p=PlannerPalette();ratio=contrast(p.startGlyph,p.startFill)}
        try checks.check(name+" ▶ on its disc 4.5:1",ratio>=4.5)
    }

    // A click on the control starts the block; a press that drags moves it (even from the top, where a resize would start).
    play.mouseDown(with:mouse(.leftMouseDown,play,NSPoint(x:12,y:12)));play.mouseUp(with:mouse(.leftMouseUp,play,NSPoint(x:12,y:12)))
    try checks.check("a click on the control starts the block",started==["focus"] && changed.isEmpty)
    // The pointer's path in window coordinates, fixed before the block (and its control) starts moving under it.
    let path=[NSPoint(x:12,y:2),NSPoint(x:13,y:4),NSPoint(x:12,y:32),NSPoint(x:12,y:62)]
    let events=zip([NSEvent.EventType.leftMouseDown,.leftMouseDragged,.leftMouseDragged,.leftMouseDragged],path).map{mouse($0,play,$1)}
    let release=mouse(.leftMouseUp,play,path[3])
    // Round 4: the last change's toast is up when the next drag starts; the drag folds it, once.
    var gestures=0;view.onGestureBegan={gestures+=1}
    view.showToast("Bloque creado",undo:{})
    try snapshot(view,root.appendingPathComponent("light-day-drag-by-control-0-toast.png"))
    play.mouseDown(with:events[0]);play.mouseDragged(with:events[1])
    try checks.check("under 4 px the press stays the control's",grid.gesture==nil && !play.handedOff)
    try checks.check("a press that has not moved yet leaves the toast and shows no grip",view.toast != nil && gestures==0 && !block.grip)
    play.mouseDragged(with:events[2])
    let moving={if case .move(let id,_,_,_)? = grid.gesture{return id=="focus"};return false}()
    try checks.check("once the drag starts the previous toast is gone and the moving block shows its grip",
        view.toast==nil && gestures==1 && grid.itemViews["focus"]!.grip && grid.gripID=="focus")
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
    try nowLineChecks(root,checks,items:items)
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

/// The start/finish disc pinned to the box's top-right padding: 6 px in from the visible right edge, level with the
/// title (centred in a one-row box).
func discPinned(_ item:PlannerItemView)->Bool{
    guard let play=item.play else{return false}
    let right=min(item.bounds.width,item.placement.uncovered ?? item.bounds.width)
    let disc=play.discRect.offsetBy(dx:play.frame.minX,dy:play.frame.minY)
    if item.placement.short{ return abs(disc.midY-item.bounds.midY)<0.51 && disc.maxX<=right-item.border-6+0.01 && disc.maxX>=right-item.border-10 }
    return abs(disc.maxX-(right-item.border-6))<0.01 && abs(disc.minY-((item.bandLayout?.titleTop ?? item.border+6)-2))<0.01
}
/// Whether row `row` of `item` draws the 3 px accent tick at its left (the active task of the running block).
func tickDrawn(_ view:PlannerView,_ item:PlannerItemView,row:Int,dark:Bool,_ bitmap:NSBitmapImageRep?=nil)->Bool{
    guard let band=item.bandLayout?.bands.bands.dropFirst(row).first else{return false}
    var accent=NSColor.black
    (dark ? NSAppearance(named:.darkAqua)!:NSAppearance(named:.aqua)!).performAsCurrentDrawingAppearance{accent=PlannerPalette().active.usingColorSpace(.sRGB)!}
    let point=item.convert(NSPoint(x:band.rect.minX+1.5,y:band.rect.minY+7),to:view)
    return same(pixel(bitmap ?? render(view),point),accent,0.1)
}
/// Whether the row draws an outline of its own (a ring in the accent on its right edge).
func rowRing(_ view:PlannerView,_ item:PlannerItemView,row:Int,dark:Bool,_ bitmap:NSBitmapImageRep)->Bool{
    guard let band=item.bandLayout?.bands.bands.dropFirst(row).first else{return false}
    var accent=NSColor.black
    (dark ? NSAppearance(named:.darkAqua)!:NSAppearance(named:.aqua)!).performAsCurrentDrawingAppearance{accent=PlannerPalette().active.usingColorSpace(.sRGB)!}
    return [NSPoint(x:band.rect.maxX-0.75,y:band.rect.midY),NSPoint(x:band.rect.midX,y:band.rect.minY+0.5)].contains{
        same(pixel(bitmap,item.convert($0,to:view)),accent,0.15)}
}

/// The now line runs across a block too and breaks only around its text and controls (title, summary, rows' text,
/// ■), never across the whole box; «15:20» sits in the hour gutter level with it, in the now red at 4.5:1, and the
/// hour label it would touch gives way. Checked on the segments and on the pixels, light, dark and «Aumentar contraste».
func nowLineChecks(_ root:URL,_ checks:Checks,items:[PlannerItem])throws{
    for (name,appearance) in [("light",NSAppearance.Name.aqua),("dark",.darkAqua),("light-hc",.accessibilityHighContrastAqua),("dark-hc",.accessibilityHighContrastDarkAqua)]{
        let dark=name.hasPrefix("dark"),high=name.hasSuffix("hc")
        Theme.systemIncreasesContrast=high
        defer{Theme.systemIncreasesContrast=false}
        var running=state(.day,items:items);running.now=at(15+20/60.0)
        running.items[0].active=true;running.items[0].session=span(15,15+20/60.0)
        let view=PlannerView(state:running);view.frame=NSRect(x:0,y:0,width:1440,height:900)
        let window=host(view,dark:dark);window.appearance=NSAppearance(named:appearance);view.scroll(toHour:14)
        let grid=view.grid
        let bitmap=render(view)
        let line=grid.nowLine!,focusView=grid.itemViews["focus"]!,block=focusView.frame
        try checks.check(name+" a running 2 h block with three rows keeps its summary line",focusView.bandLayout?.subTop != nil
            && focusView.bandLayout?.bands.bands.count==3)
        let guards=focusView.lineGuards.map{grid.convert($0,from:focusView)}.filter{$0.minY-1<=line.dot.y+1.5 && $0.maxY+1>=line.dot.y}
        let inside=line.segments.filter{$0.maxX>block.minX && $0.minX<block.maxX}
        let interior=inside.map{max(0,min($0.maxX,block.maxX)-max($0.minX,block.minX))}.reduce(0,+)
        let control=focusView.play.map{grid.convert($0.convert($0.discRect,to:focusView),from:focusView)}!
        try checks.check(name+" the now line runs into the block and across its empty room (\(Int(interior)) of \(Int(block.width)) px), the dot kept",
            !inside.isEmpty && interior>=block.width*0.3 && line.segments.first!.minX<=grid.geometry.columnX(0)+1.5
            && inside.contains{$0.minX<=block.minX+focusView.border && $0.maxX>block.minX+focusView.border+2})
        try checks.check(name+" it breaks only around the title, the summary and ■ (\(guards.count) guards on the line), never through them",
            guards.count>=2 && guards.contains{$0.intersects(control)} && line.segments.allSatisfy{seg in guards.allSatisfy{!$0.intersects(seg)}})
        var nowColour=NSColor.black,ground=NSColor.black,label=NSColor.black,surface=NSColor.black
        NSAppearance(named:appearance)!.performAsCurrentDrawingAppearance{
            let p=PlannerPalette()
            nowColour=p.now.usingColorSpace(.sRGB)!;ground=p.background.usingColorSpace(.sRGB)!;label=p.nowText.usingColorSpace(.sRGB)!;surface=ground}
        let y=line.dot.y+0.75
        let crossed=guards.map{pixel(bitmap,grid.convert(NSPoint(x:$0.midX,y:y),to:view))}
        let drawn=inside.filter{$0.width>=6}.map{pixel(bitmap,grid.convert(NSPoint(x:$0.midX,y:y),to:view))}
        try checks.check(name+" pixels: the now colour shows inside the block beside its text, never on the text or ■",
            !drawn.isEmpty && drawn.allSatisfy{same($0,nowColour,0.12)} && !crossed.contains{same($0,nowColour,0.12)} && !same(drawn[0],ground,0.05))
        // The time in the gutter.
        let time=grid.nowLabel
        let hours=grid.hourLabels
        try checks.check(name+" «15:20» sits in the gutter level with the line, clear of the dot and of every hour label",
            time?.text=="15:20" && time.map{$0.rect.maxX<=line.dot.x-4-2 && $0.rect.minX>=2 && abs($0.rect.midY-y)<=1} == true
            && hours.allSatisfy{!$0.rect.intersects(time!.rect)} && hours.contains{$0.hour==15} && hours.contains{$0.hour==16})
        let shown=stride(from:time!.rect.minX,to:time!.rect.maxX,by:0.5).flatMap{x in stride(from:time!.rect.minY,to:time!.rect.maxY,by:0.5).map{NSPoint(x:x,y:$0)}}
            .map{pixel(bitmap,grid.convert($0,to:view))}
        try checks.check(name+" the time is drawn in its own red, 4.5:1 on the gutter (\(String(format:"%.2f",contrast(label,surface))):1)",
            shown.contains{same($0,label,0.1)} && contrast(label,surface)>=4.5 && contrast(nowColour,surface)>=3)
        try snapshot(view,root.appendingPathComponent("\(name)-day-1440-now-line.png"))
        if !high{
            // P3: only the running block marks its active task (semibold + accent tick), with no ring of its own; «tight»
            // also lists that task as active, but its session is not the one running.
            let tightView=grid.itemViews["tight"]!
            try checks.check(name+" the running block marks its active row with the accent tick and no inner outline",
                tickDrawn(view,focusView,row:0,dark:dark,bitmap) && !tickDrawn(view,focusView,row:1,dark:dark,bitmap) && !rowRing(view,focusView,row:0,dark:dark,bitmap))
            try checks.check(name+" a block that is not running marks no row",!tickDrawn(view,tightView,row:0,dark:dark,bitmap))
            // P5: the running block's control is ■ «Terminar bloque» in the same place, always shown; a click finishes it.
            var started:[String]=[],finished:[String]=[]
            view.onStart={started.append($0)};view.onFinish={finished.append($0)}
            let play=focusView.play!
            try checks.check(name+" a running block shows ■ «Terminar bloque» at the top-right padding",
                play.running && !play.isHidden && play.toolTip==PlannerStartButton.finishLabel && discPinned(focusView)
                && focusView.accessibilityCustomActions()?.map(\.name)==[PlannerStartButton.finishLabel])
            play.mouseDown(with:mouse(.leftMouseDown,play,NSPoint(x:12,y:12)));play.mouseUp(with:mouse(.leftMouseUp,play,NSPoint(x:12,y:12)))
            try checks.check(name+" a click on ■ finishes the block (never starts it)",finished==["focus"] && started.isEmpty)
            try snapshot(view,root.appendingPathComponent("\(name)-day-1440-switch-before.png"))
            // The active task switched to the third row: the tick follows it.
            var switched=running;switched.items[0].parts[0].active=false;switched.items[0].parts[2].active=true
            view.update(switched)
            let after=render(view),moved=grid.itemViews["focus"]!
            try checks.check(name+" after a switch the tick marks the new active row only",
                tickDrawn(view,moved,row:2,dark:dark,after) && !tickDrawn(view,moved,row:0,dark:dark,after))
            try snapshot(view,root.appendingPathComponent("\(name)-day-1440-switch-after.png"))
            // The now line level with a short row («✓ Revisar presupuesto»): it breaks around the row's text only and
            // runs on through the rest of the row and the block.
            let row=moved.bandLayout!.bands.bands[1].rect,trackY=moved.convert(NSPoint(x:0,y:row.midY),to:grid).y
            let geometry=grid.geometry,hour=15+(trackY-geometry.y(hour:15))/(geometry.y(hour:16)-geometry.y(hour:15))
            var level=switched;level.now=at(Double(hour));level.items[0].session=span(15,Double(hour))
            view.update(level)
            let rowBitmap=render(view)
            let rowLine=grid.nowLine!,box=grid.itemViews["focus"]!,rowInGrid=box.convert(row,to:grid)
            let text=box.lineGuards.map{grid.convert($0,from:box)}.filter{$0.minY<=rowLine.dot.y+1.5 && $0.maxY>=rowLine.dot.y}
            // The pieces of the line from the row's left edge to the block's right edge (the last one runs on past the block).
            let after2=rowLine.segments.map{$0.intersection(NSRect(x:rowInGrid.minX,y:$0.minY,width:box.frame.maxX-rowInGrid.minX,height:$0.height))}.filter{!$0.isEmpty}
            try checks.check(name+" the now line level with a task row breaks at its text and runs on beside it",
                abs(rowLine.dot.y+0.75-trackY)<2 && !text.isEmpty && rowLine.segments.allSatisfy{s in text.allSatisfy{!$0.intersects(s)}}
                && after2.reduce(0){$0+$1.width}>=rowInGrid.width*0.4
                && after2.filter{$0.width>=6}.allSatisfy{same(pixel(rowBitmap,grid.convert(NSPoint(x:$0.midX,y:rowLine.dot.y+0.75),to:view)),nowColour,0.12)})
            try snapshot(view,root.appendingPathComponent("\(name)-day-1440-now-line-row.png"))
            // At 15:05 the 15:00 label would touch «15:05»: it gives way, the others stay.
            var early=running;early.now=at(15+5/60.0);early.items[0].session=span(15,15+5/60.0)
            view.update(early)
            let close=grid.hourLabels.map(\.hour)
            try checks.check(name+" at 15:05 the 15:00 label gives way to the time; 14:00 and 16:00 stay",
                grid.nowLabel?.text=="15:05" && !close.contains(15) && close.contains(14) && close.contains(16)
                && grid.hourLabels.allSatisfy{!$0.rect.intersects(grid.nowLabel!.rect)})
            try snapshot(view,root.appendingPathComponent("\(name)-day-1440-now-line-1505.png"))
        }
        window.close()
    }
}

/// A task typed into a 2 h block with tasks and into a 30-min block, in Día 1440 and 3 días 560, light and dark: the
/// draft is a row inside the block, never over its rows; the hint sits in it or is left out.
func draftMatrix(_ root:URL,_ checks:Checks,parts:[PlannerBlockPart])throws{
    var focus=PlannerItem(id:"focus",kind:.block,title:"Bloque de foco de la tarde",start:at(15),end:at(17),depth:.deep,editable:true)
    focus.parts=parts
    var half=PlannerItem(id:"half",kind:.block,title:"Llamada",start:at(18),end:at(18.5),depth:.shallow,editable:true)
    half.parts=[parts[2]]
    for (mode,width) in [(PlannerMode.day,CGFloat(1440)),(.threeDays,560)]{ for dark in [false,true]{ for id in ["focus","half"]{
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
                row.minX>=boxView.border+11+min(40,boxView.draftTitleRoom) && row.minY<boxView.border+6+PlannerText.titleLine)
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
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:edge.x,y:edge.y+40)))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:edge.x,y:edge.y+62)))
    let middle=grid.itemViews["focus"]!,layout=middle.bandLayout!
    try checks.check("mid-resize a 3-row 2 h block grows and its rows stay put at the top, one height, inside the box",
        middle.frame.height>box.height+50 && before.bands.count==3 && layout.bands.bands.count==3
        && zip(layout.bands.bands,before.bands).allSatisfy{$0.rect==$1.rect}
        && layout.bands.bands.allSatisfy{middle.bounds.contains($0.rect) && $0.rect.height==PlannerBands.row} && layout.bands.bands[0].rect.minY==layout.area.minY)
    try snapshot(view,root.appendingPathComponent("light-day-1440-resize-middle.png"))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:edge.x,y:edge.y+62)))
    try checks.check("on release the block keeps its new end (18:00)",changed.count==1 && changed[0].0=="focus" && changed[0].2==at(18))
    try snapshot(view,root.appendingPathComponent("light-day-1440-resize-after.png"))
    window.close()
}

/// A 15-min block later today at 560 px: a quiet ▶ disc shows without hover (it can be started), the hovered
/// control never covers its title, and the rest of the box can still be grabbed to move it.
func shortBlockChecks(_ root:URL,_ checks:Checks)throws{
    let quick=PlannerItem(id:"quick",kind:.block,title:"Responder a Marta",start:at(14),end:at(14.25),depth:.shallow,editable:true)
    let past=PlannerItem(id:"past",kind:.block,title:"Repaso de la mañana",start:at(10),end:at(10.25),depth:.deep,editable:true)
    for (mode,width) in [(PlannerMode.threeDays,CGFloat(560)),(.day,560)]{ for dark in [false,true]{
        let view=PlannerView(state:state(mode,items:[quick,past]));view.frame=NSRect(x:0,y:0,width:width,height:700)
        let window=host(view,dark:dark);view.scroll(toHour:9.5)
        let grid=view.grid,item=grid.itemViews["quick"]!,play=item.play!
        let name="\(dark ? "dark":"light")-\(mode == .day ? "day":"3days")-560 15-min block"
        let titleEnd=item.border+11+item.textWidth-item.controlReserve
        try checks.check(name+": at rest a quiet ▶ disc shows on today's coming block (none on a past one), inside its outline",
            !play.isHidden && play.resting && grid.itemViews["past"]!.play!.isHidden
            && item.bounds.insetBy(dx:item.border,dy:item.border).contains(play.convert(play.discRect,to:item)))
        try snapshot(view,root.appendingPathComponent("\(dark ? "dark":"light")-\(mode == .day ? "day":"3days")-560-short-block-rest.png"))
        grid.hover(id:"quick")
        try checks.check(name+": hovered, the control sits right of the title's room, inside the box, never over the title",
            !play.isHidden && !play.resting && play.frame.minX>=titleEnd && item.bounds.insetBy(dx:0,dy:-4).contains(play.frame) && titleEnd-item.border-11>=40
            && item.bounds.insetBy(dx:item.border,dy:item.border).contains(play.convert(play.discRect,to:item)))
        // A press on the body (left of the control) is the grid's: it moves the block.
        let body=item.convert(NSPoint(x:item.border+20,y:item.bounds.midY),to:grid)
        let hit=window.contentView!.hitTest(grid.convert(body,to:view.superview ?? view))
        try checks.check(name+": the body stays grabbable (a press there is not the control's)",!(hit is PlannerStartButton))
        try snapshot(view,root.appendingPathComponent("\(dark ? "dark":"light")-\(mode == .day ? "day":"3days")-560-short-block-hover.png"))
        window.close()
    }}
}

/// Round 4: a finished block (un bloque = una sesión) keeps a quiet ✓ where its control was, never ▶; its line says
/// «Terminado · 58 min de 2 h». While its hours last, hovering the ✓ offers ↻ «Reanudar bloque».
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
    for dark in [false,true]{
        let view=PlannerView(state:state(.day,items:[block,calm]));view.frame=NSRect(x:0,y:0,width:1440,height:900)
        let window=host(view,dark:dark);view.scroll(toHour:9.5)
        let name=dark ? "dark":"light",grid=view.grid
        var started:[String]=[],resumed:[String]=[],finished:[String]=[]
        view.onStart={started.append($0)};view.onResume={resumed.append($0)};view.onFinish={finished.append($0)}
        for id in ["focus","calm"]{
            let item=grid.itemViews[id]!,play=item.play!
            try checks.check(name+" \(id): a finished block shows ✓ in its control's spot at rest, never ▶",
                !play.isHidden && play.mode == .finished && play.toolTip==PlannerStartButton.finishedLabel && discPinned(item)
                && item.bandLayout?.subTop != nil)
            // A press on the ✓ is the grid's (select or move), never a second start.
            let disc=play.convert(NSPoint(x:play.bounds.midX,y:play.bounds.midY),to:view.superview ?? view)
            try checks.check(name+" \(id): the ✓ takes no press; nothing on the block starts it again",
                !(window.contentView!.hitTest(disc) is PlannerStartButton) && !item.startable)
        }
        try snapshot(view,root.appendingPathComponent("\(name)-day-1440-block-finished.png"))
        // The ended hours («calm», 10–11:30 before now) keep ✓ on hover; «focus» (until 17:00) offers ↻.
        grid.hover(id:"calm")
        let calmPlay=grid.itemViews["calm"]!.play!
        try checks.check(name+" a finished block whose hours ended keeps ✓ on hover, with no resume or start action",
            calmPlay.mode == .finished && grid.itemViews["calm"]!.accessibilityCustomActions()?.isEmpty != false)
        // Its press is a click: it opens (selects) the block, never resumes or starts it.
        try checks.check(name+" VoiceOver's press on a finished block opens it, never resumes or starts it",
            grid.itemViews["calm"]!.accessibilityPerformPress() && view.selectedID=="calm" && resumed.isEmpty && started.isEmpty && finished.isEmpty)
        grid.select(nil)
        grid.hover(id:"focus")
        let item=grid.itemViews["focus"]!,play=item.play!
        try checks.check(name+" hovering a finished block that can go on shows ↻ «Reanudar bloque»",
            play.mode == .resume && play.toolTip==PlannerStartButton.resumeLabel && !play.isHidden
            && item.accessibilityCustomActions()?.map(\.name)==[PlannerStartButton.resumeLabel])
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

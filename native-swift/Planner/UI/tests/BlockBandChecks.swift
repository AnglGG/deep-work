import AppKit
@testable import PlannerUI

/// A block's tasks as bands inside it, the compact start control (click starts, drag moves) and the drafts that add
/// a task to a block instead of an overlapping event.
func blockBandChecks(_ root:URL,_ checks:Checks)throws{
    let parts=[PlannerBlockPart(id:"t1",title:"Práctica 4 de Redes: subredes, VLAN y el informe final de la práctica",minutes:45,realMinutes:30,distractionMinutes:10,active:true),
               PlannerBlockPart(id:"t2",title:"Revisar presupuesto",minutes:30,realMinutes:28,done:true),
               PlannerBlockPart(id:"t3",title:"Llamar al gestor",minutes:30)]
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
                // Text on plain ground: each row's text line ends above its 3 px bar.
                && rects.allSatisfy{PlannerBands.track($0).minY-1>=$0.minY+(compact ? -1.5:1.5)+PlannerText.subLine-0.01 && PlannerBands.track($0).height==3}
                // Each bar stays at least 4 px clear of the next row's letters.
                && barClearance(layout)>=4-0.01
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

    // One height whatever the minutes (45 and 30 alike); the bar, not the row, tells the time.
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

    // Distraction is the red token, in light and dark: on the row's bar, its words and the block's summary.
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
    let band=block.bandLayout!.bands.bands[0],track=PlannerBands.track(band.rect),lost=PlannerBands.lostRect(band.part,in:track)!
    let drawn=pixel(render(view),block.convert(NSPoint(x:lost.midX,y:lost.midY),to:view))
    var expected=NSColor.black
    // The soft mark red (the now line's red at 55 %) over the row's track: red, never the brick of the text.
    NSAppearance(named:.aqua)!.performAsCurrentDrawingAppearance{
        let mark=PlannerPalette().distractionMark.usingColorSpace(.sRGB)!,under=PlannerPalette().rowTrack.usingColorSpace(.sRGB)!,a=mark.alphaComponent
        func mix(_ x:CGFloat,_ y:CGFloat)->CGFloat{x*a+y*(1-a)}
        expected=NSColor(srgbRed:mix(mark.redComponent,under.redComponent),green:mix(mark.greenComponent,under.greenComponent),blue:mix(mark.blueComponent,under.blueComponent),alpha:1)}
    try checks.check("the distracted share of a row's bar is drawn in the soft mark red",same(drawn,expected) && drawn.redComponent>drawn.greenComponent+0.2)
    try checks.check("its share is the distracted minutes at the end of the real time, on the bar under the text",
        abs(lost.maxX-PlannerBands.realRect(band.part,in:track).maxX)<0.01 && abs(lost.width-track.width*10/45)<0.01 && lost.minY>=band.rect.minY+1.5+PlannerText.subLine)
    let tail=PlannerItemView.rowTail(band.part,more:0,room:band.rect.width-12)
    try checks.check("a row with distraction says «10 min distraído» in red, then «30 de 45 min»",
        tail.map(\.text)==["10 min distraído"," · ","30 de 45 min"] && tail.map(\.red)==[true,false,false])
    // P2/P8: the row names the app; a narrow row turns to the compact «10′ Instagram · 30/45′», then drops the app.
    var named=parts[0];named.distractionApp="Instagram"
    let wideTail=PlannerItemView.rowTail(named,more:0,room:400,title:"Práctica 4")
    let narrowTail=PlannerItemView.rowTail(named,more:0,room:190,title:"Práctica 4 de Redes")
    let tinyTail=PlannerItemView.rowTail(named,more:0,room:120,title:"Práctica 4 de Redes")
    try checks.check("the distracted row names its app («10 min Instagram · 30 de 45 min»), compact when narrow (\(narrowTail.map(\.text).joined()) / \(tinyTail.map(\.text).joined()))",
        wideTail.map(\.text)==["10 min Instagram"," · ","30 de 45 min"] && wideTail.map(\.red)==[true,false,false]
        && narrowTail.first?.text.hasPrefix("10′")==true && narrowTail.first?.red==true && narrowTail.last?.text=="30/45′"
        && tinyTail.map(\.text)==["10′"," · ","30/45′"] && tinyTail.first?.red==true && PlannerBands.time(parts[2],compact:true)=="30′")
    // Round 4: hours stay hours in the compact form («10′/2 h 30», never «10/150′»); the long form while it fits.
    let long=PlannerBlockPart(id:"l",title:"Memoria",minutes:150,realMinutes:10)
    try checks.check("compact times keep hours as hours («\(PlannerBands.time(long,compact:true))»)",
        PlannerBands.time(long,compact:true)=="10′/2 h 30" && PlannerBands.time(long)=="10 min de 2 h 30"
        && PlannerBands.time(PlannerBlockPart(id:"x",title:"x",minutes:150,realMinutes:70),compact:true)=="1 h 10/2 h 30"
        && PlannerBands.time(PlannerBlockPart(id:"x",title:"x",minutes:90),compact:true)=="1 h 30"
        && PlannerBands.time(PlannerBlockPart(id:"x",title:"x",minutes:45,realMinutes:18),compact:true)=="18/45′")
    try checks.check("a row takes the long time while it fits and the compact one only when it does not",
        PlannerItemView.rowTail(long,more:0,room:400,title:"Memoria").map(\.text)==["10 min de 2 h 30"]
        && PlannerItemView.rowTail(long,more:0,room:150,title:"Memoria del trabajo final").map(\.text)==["10′/2 h 30"])
    try checks.check("a block's only task whose time the summary already says keeps just its red distraction",
        PlannerItemView.rowTail(long,more:0,room:400,title:"Memoria",time:false).isEmpty
        && PlannerItemView.rowTail(parts[0],more:0,room:400,title:"Práctica",time:false).map(\.text)==["10 min distraído"])
    try checks.check("each row's help tag tells the block's share, not the task's estimate",
        PlannerBands.help(named)=="Práctica 4 de Redes: subredes, VLAN y el informe final de la práctica · 30 de 45 min de atención en este bloque · 10 min en Instagram"
        && (block.toolTip ?? "").contains("de atención en este bloque"))
    // The block's summary is the sum of its rows (with done count when tasks are done).
    let summary=PlannerText.rowsSummary(focus)!
    let rowsReal=parts.reduce(0){$0+$1.realMinutes},rowsLost=parts.reduce(0){$0+$1.distractionMinutes}
    try checks.check("the block's summary sums its rows («\(summary.time) · \(summary.distracted ?? "")»)",
        summary.time=="1/3 hechas · "+PlannerText.duration(rowsReal)+" de 2 h" && summary.distracted==PlannerText.duration(rowsLost)+" distraído"
        && PlannerText.figure(focus,now:now)==nil)
    var running=focus;running.active=true
    try checks.check("a running block's line says «En curso · 1/3 hechas · 58 min de 2 h · 10 min distraído»",
        PlannerText.figure(running,now:now)=="1/3 hechas · 58 min de 2 h · 10 min distraído" && PlannerText.sub({var r=running;r.subtitle=nil;return r}(),now:now,calendar:utc).text=="En curso · 1/3 hechas · 58 min de 2 h · 10 min distraído")
    // Time-free AI task rows: no fake planned minutes, factual real time only when > 0, and 1-click inline checkbox on the block.
    let aiIdle=PlannerBlockPart(id:"ai1",title:"Programar CTAs cutmax"),aiWorked=PlannerBlockPart(id:"ai2",title:"Formatos budky",realMinutes:18,distractionMinutes:5,distractionApp:"Instagram")
    try checks.check("time-free AI rows omit fake minutes and keep only factual real time and distraction",
        PlannerBands.time(aiIdle).isEmpty && PlannerBands.time(aiIdle,compact:true).isEmpty
            && PlannerBands.time(aiWorked)=="18 min" && PlannerBands.time(aiWorked,compact:true)=="18′"
            && PlannerItemView.rowTail(aiIdle,more:0,room:300,title:aiIdle.title).isEmpty
            && PlannerItemView.rowTail(aiWorked,more:0,room:300,title:aiWorked.title).map(\.text)==["5 min Instagram"," · ","18 min"]
            && PlannerBands.help(aiIdle)=="Programar CTAs cutmax"
            && PlannerBands.help(aiWorked)=="Formatos budky · 18 min · 5 min en Instagram")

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
    try checks.check("↵ adds the task without fake planned minutes, and creates no event",
        tasks.count==1 && tasks[0]==("focus","Preparar la memoria",0) && created.isEmpty && grid.draft==nil && grid.draftBlock==nil)
    // 1-click checkbox directly on a time-free AI task row toggles it without opening the card or dragging.
    var aiBlock=PlannerItem(id:"ai",kind:.block,title:"Trabajo",start:at(15),end:at(17),depth:.deep,editable:true)
    aiBlock.parts=[aiIdle,aiWorked]
    view.update(state(.day,items:[aiBlock]))
    var toggledOnGrid:[(String,String)]=[],opened:[String]=[]
    view.onToggleBlockTask={toggledOnGrid.append(($0,$1))}
    view.detail={opened.append($0);return nil}
    let aiView=grid.itemViews["ai"]!,firstRow=aiView.bandLayout!.bands.bands[0].rect
    let checkCenter=aiView.convert(NSPoint(x:PlannerItemView.checkboxRect(in:firstRow).midX,y:PlannerItemView.checkboxRect(in:firstRow).midY),to:grid)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,checkCenter));grid.mouseUp(with:mouse(.leftMouseUp,grid,checkCenter))
    try checks.check("clicking a task's inline checkbox on the block toggles it directly without opening the card",
        toggledOnGrid.count==1 && toggledOnGrid[0]==("ai","ai1") && opened.isEmpty)
    view.update(state(.day,items:items))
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
/// The smallest room, in px, between a row's bar and the cap height of the next row's letters (the draft row's
/// ground and field when one follows the rows).
func barClearance(_ layout:PlannerItemView.BandLayout)->CGFloat{
    let font=PlannerText.bandFont,natural=font.ascender-font.descender+font.leading
    func capTop(_ row:NSRect)->CGFloat{
        let top=PlannerBands.track(row).minY-1-PlannerText.subLine
        return top+(PlannerText.subLine-natural)/2+(font.ascender-font.capHeight)
    }
    let rects=layout.bands.bands.map(\.rect)
    var gaps=zip(rects,rects.dropFirst()).map{capTop($1)-PlannerBands.track($0).maxY}
    if let draft=layout.bands.draftRect,let last=rects.last{ gaps.append(draft.minY+(font.ascender-font.capHeight)-PlannerBands.track(last).maxY) }
    return gaps.min() ?? .infinity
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

/// The now line never runs through a block: it stops at each box's edges (the gutter dot and the stretches between
/// boxes stay), checked on its segments and on the pixels where it would cross the block's text.
func nowLineChecks(_ root:URL,_ checks:Checks,items:[PlannerItem])throws{
    for dark in [false,true]{
        var running=state(.day,items:items);running.now=at(15+20/60.0)
        running.items[0].active=true;running.items[0].session=span(15,15+20/60.0)
        let view=PlannerView(state:running);view.frame=NSRect(x:0,y:0,width:1440,height:900)
        let window=host(view,dark:dark);view.scroll(toHour:14)
        let grid=view.grid,line=grid.nowLine!,block=grid.itemViews["focus"]!.frame
        let name=dark ? "dark":"light"
        try checks.check(name+" a running 2 h block with three rows keeps its summary line",grid.itemViews["focus"]!.bandLayout?.subTop != nil
            && grid.itemViews["focus"]!.bandLayout?.bands.bands.count==3)
        let inset=PlannerGrid.nowInset
        try checks.check(name+" the now line is interrupted at the block (it stops 4 px into its edge, short of its rows and text), dot kept",
            !line.segments.isEmpty && line.segments.allSatisfy{seg in grid.placements.filter{$0.day==0}.allSatisfy{!$0.frame.insetBy(dx:inset,dy:0).intersects(seg)}}
            && line.segments.first!.minX<=grid.geometry.columnX(0)+1.5 && line.segments.contains{$0.maxX<=block.minX+inset+0.01}
            && inset<PlannerItemView.rowInset)
        var nowColour=NSColor.black,ground=NSColor.black
        (dark ? NSAppearance(named:.darkAqua)!:NSAppearance(named:.aqua)!).performAsCurrentDrawingAppearance{
            nowColour=PlannerPalette().now.usingColorSpace(.sRGB)!;ground=PlannerPalette().background.usingColorSpace(.sRGB)!}
        let y=line.dot.y+0.75
        // Across the block's inside, at the line's height: no pixel in the now colour; at its edge the line still shows.
        let bitmap=render(view)
        let crossing=stride(from:block.minX+inset+1,to:block.maxX-inset-1,by:2).map{pixel(bitmap,grid.convert(NSPoint(x:$0,y:y),to:view))}
        let outside=pixel(bitmap,grid.convert(NSPoint(x:block.minX+2.5,y:y),to:view))
        try checks.check(name+" no now-line pixel inside the block; the line still shows beside it",
            !crossing.contains{same($0,nowColour,0.12)} && same(outside,nowColour,0.12) && !same(outside,ground,0.05))
        try snapshot(view,root.appendingPathComponent("\(name)-day-1440-now-line.png"))
        // P3: only the running block marks its active task (semibold + accent tick), with no ring of its own; «tight»
        // also lists that task as active, but its session is not the one running.
        let focusView=grid.itemViews["focus"]!,tightView=grid.itemViews["tight"]!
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
        if dark{
            // The now line level with the first row's red distraction bar: it stops at the block, the bar stays clear.
            let row=moved.bandLayout!.bands.bands[0].rect,trackY=moved.convert(NSPoint(x:0,y:PlannerBands.track(row).midY),to:grid).y
            let geometry=grid.geometry,hour=15+(trackY-geometry.y(hour:15))/(geometry.y(hour:16)-geometry.y(hour:15))
            var level=running;level.now=at(Double(hour));level.items[0].session=span(15,Double(hour))
            view.update(level)
            let line=grid.nowLine!,box=grid.itemViews["focus"]!.frame
            try checks.check("dark the now line beside a red distraction bar stops at the block's edge",abs(line.dot.y-trackY)<2
                && line.segments.allSatisfy{!box.insetBy(dx:PlannerGrid.nowInset,dy:0).intersects($0)})
            try snapshot(view,root.appendingPathComponent("dark-day-1440-now-line-red-bar.png"))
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
        if let layout=boxView.bandLayout{
            try checks.check(name+": each bar stays ≥4 px clear of the next title (\(String(format:"%.1f",barClearance(layout))) px)",barClearance(layout)>=4-0.01)
        }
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
/// «Terminado · 58 min de 2 h · 10 min distraído». While its hours last, hovering the ✓ offers ↻ «Reanudar bloque».
func finishedChecks(_ root:URL,_ checks:Checks,parts:[PlannerBlockPart])throws{
    var done=parts;done[0].active=false
    var block=PlannerItem(id:"focus",kind:.block,title:"Bloque de foco de la tarde",start:at(15),end:at(17),depth:.deep,editable:true)
    block.parts=done;block.finished=true;block.resumable=true;block.session=span(15,15+58/60.0)
    var calm=PlannerItem(id:"calm",kind:.block,title:"Correo y avisos",start:at(10),end:at(11.5),depth:.shallow,editable:true)
    calm.parts=[PlannerBlockPart(id:"c1",title:"Correo",minutes:60,realMinutes:40),PlannerBlockPart(id:"c2",title:"Avisos",minutes:30,realMinutes:10)]
    calm.finished=true;calm.session=span(10,11)
    try checks.check("a finished block's line says «Terminado · 1/3 hechas · 58 min de 2 h · 10 min distraído»; with no distraction or done tasks it leaves those out",
        PlannerText.sub(block,now:now,calendar:utc).text=="Terminado · 1/3 hechas · 58 min de 2 h · 10 min distraído"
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
            calmPlay.mode == .finished && !grid.itemViews["calm"]!.accessibilityPerformPress() && grid.itemViews["calm"]!.accessibilityCustomActions()?.isEmpty != false)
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

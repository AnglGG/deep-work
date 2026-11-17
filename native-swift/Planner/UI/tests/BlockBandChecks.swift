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
            // Bands follow the task order and never overlap.
            let rects=layout.bands.bands.map(\.rect)
            inside=inside && zip(rects,rects.dropFirst()).allSatisfy{$0.maxY<=$1.minY}
        }
        try checks.check(name+": inside the block, in order, without overlap",inside)
        let focusLayout=view.grid.itemViews["focus"]!.bandLayout!,tightLayout=view.grid.itemViews["tight"]!.bandLayout!
        try checks.check(name+": a 2 h block shows its three tasks; one hour shows what fits and «+N»",
            focusLayout.bands.bands.count==3 && focusLayout.bands.more==0 && tightLayout.bands.more>0 && tightLayout.bands.bands.count>=1
            && tightLayout.bands.bands.count+tightLayout.bands.more==3)
        if mode == .threeDays && width<1000{
            try checks.check(name+": a narrow block gets the bare disc",view.grid.itemViews["focus"]!.play!.compact && view.grid.itemViews["focus"]!.play!.frame.width==24)
        }
        try checks.check(name+": a short block or one without tasks keeps its plain lines",
            view.grid.itemViews["short"]!.bandLayout==nil && view.grid.itemViews["empty"]!.bandLayout==nil)
        try snapshot(view,root.appendingPathComponent("\(dark ? "dark":"light")-\(mode == .day ? "day":"3days")-\(Int(width))-block-bands.png"))
        try checks.check(name+" hidden",!window.isVisible && !NSApp.isActive)
    }}

    // Heights follow the planned minutes: 45 against 30.
    let proportional=PlannerBands.layout(parts,in:NSRect(x:0,y:0,width:200,height:200),blockMinutes:120)
    try checks.check("bands are as tall as their minutes on the block's scale",
        proportional.bands.count==3 && abs(proportional.bands[0].rect.height/proportional.bands[1].rect.height-1.5)<0.01)
    let crowded=PlannerBands.layout(parts,in:NSRect(x:0,y:0,width:200,height:40),blockMinutes:45)
    try checks.check("what does not fit becomes «+N» under the bands that stay",
        crowded.bands.count==1 && crowded.more==2 && crowded.moreRect.map{$0.maxY<=40 && $0.minY>=crowded.bands[0].rect.maxY} == true)
    let cramped=PlannerBands.layout(parts,in:NSRect(x:0,y:0,width:200,height:27),blockMinutes:60)
    try checks.check("with no room for the «+N» line, the first band stays and carries «+N»",
        cramped.bands.count==1 && cramped.more==2 && cramped.moreRect==nil && cramped.bands[0].rect.maxY<=27)

    // The distraction inside a band is drawn in the distraction colour.
    let view=PlannerView(state:state(.day,items:items));view.frame=NSRect(x:0,y:0,width:1440,height:900)
    let window=host(view);view.scroll(toHour:14)
    var started:[String]=[],changed:[(String,Date,Date)]=[],created:[(Date,Date)]=[],tasks:[(String,String,Int)]=[]
    view.onStart={started.append($0)};view.onChangeBlock={changed.append(($0,$1,$2))}
    view.onCreateBlock={a,b,_,_ in created.append((a,b))};view.onCreateTaskInBlock={tasks.append(($0,$1,$2))}
    let grid=view.grid,block=grid.itemViews["focus"]!
    let band=block.bandLayout!.bands.bands[0],lost=PlannerBands.lostRect(band.part,in:band.rect)!
    let sample=block.convert(NSPoint(x:lost.minX+1.5,y:lost.midY),to:view)
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(view.bounds.width*2),pixelsHigh:Int(view.bounds.height*2),
        bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    bitmap.size=view.bounds.size;view.cacheDisplay(in:view.bounds,to:bitmap)
    let drawn=bitmap.colorAt(x:Int(sample.x*2),y:Int(sample.y*2))!.usingColorSpace(.sRGB)!
    var expected=NSColor.black
    NSAppearance(named:.aqua)!.performAsCurrentDrawingAppearance{expected=PlannerPalette().distraction.usingColorSpace(.sRGB)!}
    try checks.check("the distraction in a band uses the distraction colour",
        abs(drawn.redComponent-expected.redComponent)<0.08 && abs(drawn.greenComponent-expected.greenComponent)<0.08 && abs(drawn.blueComponent-expected.blueComponent)<0.08)
    try checks.check("its share is the distracted minutes at the end of the real fill",
        abs(lost.maxX-PlannerBands.realRect(band.part,in:band.rect).maxX)<0.01 && abs(lost.width-band.rect.width*10/45)<0.01)

    // One start control for a block with three tasks: round, top-right, clear of the title and the bands.
    func center(_ id:String)->NSPoint{let f=grid.itemViews[id]!.frame;return NSPoint(x:f.midX,y:f.minY+min(40,f.height/2))}
    grid.hover(at:center("focus"))
    let play=block.play!
    let buttons=block.subviews.filter{$0 is PlannerStartButton}
    try checks.check("one start control for a block with three tasks",buttons.count==1 && buttons[0]===play && !play.isHidden)
    let disc=play.discRect.offsetBy(dx:play.frame.minX,dy:play.frame.minY)
    try checks.check("the control is a 20 px disc (with «Empezar» on this wide block) at the top-right, never on the title or the bands",
        !play.compact && play.frame.width==PlannerStartButton.width && play.frame.height==24 && disc.width==20 && disc.height==20 && play.frame.maxX>=block.bounds.width-block.border-6
        && play.frame.minX>=block.border+11+block.textWidth-block.controlReserve && disc.maxY<=block.bandLayout!.area.minY)
    for (name,appearance) in [("light",NSAppearance(named:.aqua)!),("dark",NSAppearance(named:.darkAqua)!)]{
        var ratio=0.0
        appearance.performAsCurrentDrawingAppearance{let p=PlannerPalette();ratio=contrast(p.startGlyph,p.startFill)}
        try checks.check(name+" ▶ on its disc 4.5:1",ratio>=4.5)
    }
    let wide=PlannerStartButton.width(room:400),narrow=PlannerStartButton.width(room:200)
    try checks.check("«Empezar» beside the disc only on a wide block",!wide.compact && narrow.compact && narrow.width==24)

    // A click on the control starts the block; a press that drags moves it (even from the top, where a resize would start).
    play.mouseDown(with:mouse(.leftMouseDown,play,NSPoint(x:12,y:12)));play.mouseUp(with:mouse(.leftMouseUp,play,NSPoint(x:12,y:12)))
    try checks.check("a click on the control starts the block",started==["focus"] && changed.isEmpty)
    // The pointer's path in window coordinates, fixed before the block (and its control) starts moving under it.
    let path=[NSPoint(x:12,y:2),NSPoint(x:13,y:4),NSPoint(x:12,y:32),NSPoint(x:12,y:62)]
    let events=zip([NSEvent.EventType.leftMouseDown,.leftMouseDragged,.leftMouseDragged,.leftMouseDragged],path).map{mouse($0,play,$1)}
    let release=mouse(.leftMouseUp,play,path[3])
    play.mouseDown(with:events[0]);play.mouseDragged(with:events[1])
    try checks.check("under 4 px the press stays the control's",grid.gesture==nil && !play.handedOff)
    play.mouseDragged(with:events[2])
    let moving={if case .move(let id,_,_,_)? = grid.gesture{return id=="focus"};return false}()
    try snapshot(view,root.appendingPathComponent("light-day-drag-by-control.png"))
    play.mouseDragged(with:events[3])
    try checks.check("a drag that begins on the control hands the gesture to the grid's move",moving && play.handedOff)
    play.mouseUp(with:release)
    try checks.check("dragging by the control moves the block, without starting it",
        started==["focus"] && changed.count==1 && changed[0].0=="focus" && changed[0].1==at(16) && changed[0].2==at(18))
    var moved=view.state;moved.items[0].start=at(15);moved.items[0].end=at(17);view.update(moved)

    // Creating inside a block adds a task to it, never an overlapping event.
    let frame=grid.itemViews["focus"]!.frame,margin=frame.maxX+8
    grid.mouseDown(with:mouse(.leftMouseDown,grid,NSPoint(x:margin,y:grid.geometry.y(hour:15.5))))
    grid.mouseDragged(with:mouse(.leftMouseDragged,grid,NSPoint(x:margin,y:grid.geometry.y(hour:16.25))))
    try snapshot(view,root.appendingPathComponent("light-day-task-draft-drag.png"))
    grid.mouseUp(with:mouse(.leftMouseUp,grid,NSPoint(x:margin,y:grid.geometry.y(hour:16.25))))
    try checks.check("a drag that starts at a block's hours drafts a task in it",
        grid.draftBlock=="focus" && grid.draft?.start==at(15.5) && grid.draft?.end==at(16.25) && grid.draftHint.text==PlannerDraftHint.task
        && frame.contains(grid.draftRect(day:0,at(15.5),at(16.25))))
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
}

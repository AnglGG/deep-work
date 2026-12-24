import AppKit
@testable import PlannerUI

/// A morning of short blocks one after another, as it is and with taller hours.
func dayLookChecks(_ root:URL,_ checks:Checks)throws{
    let folder=root.appendingPathComponent("dia");try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    func block(_ id:String,_ title:String,_ a:Double,_ b:Double,done:Bool=false)->PlannerItem{
        PlannerItem(id:id,kind:.block,title:title,start:at(a),end:at(b),depth:.deep,editable:true,session:done ? span(a,b):nil,realMinutes:done ? Int((b-a)*60):0,source:"Lista",project:"Personal")
    }
    var running=block("r","Preparar los pedidos",9.25,10);running.active=true;running.session=span(9.25,9.68);running.countdown = .running(until:at(10))
    let items=[block("a","Buenos días",8.5,8.75,done:true),block("b","Rutina de la mañana",8.75,9.25,done:true),running,block("c","Correos",10,10.5),block("d","Llamar al gestor",10.5,10.75),block("e","Revisar fotos del otoño",11,12),
        PlannerItem(id:"f",kind:.event,title:"Clase de Historia de la Moda",start:at(12.5),end:at(14),account:"Universidad"),block("g","Práctica 4 de Danza",16,18),block("h","Plan de mañana",18,18.5)]
    for airy in [false,true]{
        PlannerGeometry.airy=airy
        let view=PlannerView(state:PlannerState(mode:.day,anchor:at(0),now:at(9.68),items:items,calendar:utc));view.frame=NSRect(x:0,y:0,width:900,height:720);let window=host(view)
        view.scrollToOpening();try snapshot(view,folder.appendingPathComponent(airy ? "aire.png":"ahora.png"));window.close()
    }
    // With the hours short blocks ask for.
    PlannerGeometry.airy=true;defer{PlannerGeometry.airy=false}
    let view=PlannerView(state:PlannerState(mode:.day,anchor:at(0),now:at(9.68),items:items,calendar:utc));view.frame=NSRect(x:0,y:0,width:900,height:720);let window=host(view);defer{window.close()}
    let grid=view.grid
    func box(_ id:String)->PlannerItemView{grid.itemViews[id]!}
    func texts(_ id:String)->[String]{box(id).lines.map(\.text)}
    try checks.check("day: half an hour makes the hours taller, and a quarter is a line as tall as it lasts",grid.geometry.hourHeight==PlannerGeometry.tallestHour && abs(box("a").frame.height-(PlannerGeometry.tallestHour/4-grid.geometry.air))<0.5)
    try checks.check("day: nothing is side by side for being short",grid.placements.allSatisfy{$0.lanes==1})
    for (id,said) in [("a","8:30 – 8:45 · 15 min"),("b","8:45 – 9:15 · 30 min"),("r","9:15 – 10:00"),("c","10:00 – 10:30"),("d","10:30 – 10:45"),("g","16:00 – 18:00")]{try checks.check("day: \(id) says when it is, in its place: \(texts(id))",texts(id).last.map{$0==said || $0==said+" · Personal"}==true && box(id).trailingShown==nil)}
    // Whose it is goes after the hours, whole or not at all, and the name loses nothing to it.
    try checks.check("day: whose it is, after when it is: \(texts("e")) \(texts("a"))",texts("e")==["Revisar fotos del otoño","11:00 – 12:00 · Personal"] && texts("a")==["Buenos días","8:30 – 8:45 · 15 min · Personal"])
    var far=PlannerItem(id:"z",kind:.block,title:"Revisar fotos",start:at(19.5),end:at(20.5),depth:.deep,editable:true,project:String(repeating:"Colección de otoño ",count:9));far.source="Lista"
    let own0=PlannerView(state:PlannerState(mode:.day,anchor:at(0),now:at(9.68),items:[far],calendar:utc));own0.frame=NSRect(x:0,y:0,width:900,height:720);let held=host(own0)
    try checks.check("day: one that does not fit is not there, nor half of it: \(own0.grid.itemViews["z"]!.lines.map(\.text))",own0.grid.itemViews["z"]!.lines.map(\.text)==["Revisar fotos","19:30 – 20:30"]);held.close()
    let run=box("r"),row=run.lines.map{NSRect(x:$0.x,y:$0.top,width:PlannerText.width($0.text,$0.font),height:$0.height)}
    try checks.check("day: a short block that runs is all of its colour, with its time and its buttons clear of its words",run.worked==[run.bounds] && [run.pause as NSView?,run.end,run.countdown].allSatisfy{v in v?.isHidden==false && run.bounds.contains(v!.frame) && row.allSatisfy{!$0.intersects(v!.frame)}})
    // Alone it was read as an hour: it says what it is, where the name has room to spare.
    try checks.check("day: how long is left says so, and nothing else moves for it",run.countdown!.worded && run.countdown!.text=="20 min" && run.countdown!.frame.width>PlannerText.width("20 min",run.countdown!.font)+40 && run.countdown!.frame.maxX<=run.bounds.width-15 && run.end!.frame.maxX<run.countdown!.frame.minX)
    // Paused, and past its time, the buttons are where they were: the same click does not do another thing.
    var idle=running;let places=[run.pause!.frame,run.end!.frame];idle.countdown = .paused(left:19.2*60);idle.paused=true
    view.update(PlannerState(mode:.day,anchor:at(0),now:at(9.68),items:items.map{$0.id=="r" ? idle:$0},calendar:utc))
    try checks.check("day: pausing moves no button \(places) \([box("r").pause!.frame,box("r").end!.frame])",abs(box("r").end!.frame.maxX-places[1].maxX)<1 && abs(box("r").pause!.frame.maxX-places[0].maxX)<1 && box("r").countdown!.text=="20 min")
    view.update(PlannerState(mode:.day,anchor:at(0),now:at(9.68),items:items,calendar:utc))
    var past=running;past.countdown = .running(until:at(9.6));view.update(PlannerState(mode:.day,anchor:at(0),now:at(9.68),items:items.map{$0.id=="r" ? past:$0},calendar:utc))
    try checks.check("day: nor going past its time: \(box("r").countdown!.text)",box("r").countdown!.text.hasPrefix("+") && abs(box("r").end!.frame.maxX-places[1].maxX)<1)
    view.update(PlannerState(mode:.day,anchor:at(0),now:at(9.68),items:items,calendar:utc))
    // Ended early at any minute, its colour ends between two lines.
    var cut:[String]=[]
    for length in [30,45,60,90]{for minute in stride(from:3,to:length,by:2){
        var one=block("v","Conectar pagos",19,19+Double(length)/60);one.finished=true;one.session=span(19,19+Double(minute)/60);one.realMinutes=minute
        view.update(PlannerState(mode:.day,anchor:at(0),now:at(21),items:items+[one],calendar:utc));let done=box("v")
        for edge in done.edges{for line in done.lines where line.top+0.6<edge.lowerBound && line.top+line.height-0.6>edge.upperBound{cut.append("\(length) \(minute) \(line.text)")}}
    }}
    view.update(PlannerState(mode:.day,anchor:at(0),now:at(9.68),items:items,calendar:utc))
    try checks.check("day: ended early, no line is cut: \(cut.count) \(cut.prefix(4))",cut.isEmpty)
    // In the window as it opens too, not only in a wide one, and every name is read whole beside it.
    var tried:[CGFloat]=[]
    for width in stride(from:CGFloat(640),through:780,by:20){
        let usual=PlannerView(state:PlannerState(mode:.day,anchor:at(0),now:at(9.68),items:items,calendar:utc));usual.frame=NSRect(x:0,y:0,width:width,height:720);let its=host(usual);let it=usual.grid.itemViews["r"]!
        try checks.check("day: a block of \(Int(it.bounds.width)) says how long is left with its word",it.countdown!.worded==(it.bounds.width>=600) && it.lines[0].text=="Preparar los pedidos");tried.append(it.bounds.width);its.close()
    }
    try checks.check("day: tried just over the width it asks for: \(tried)",tried.contains{$0>=600 && $0<640})
    try checks.check("day: a thin outline for what is still to come",box("c").border<1.5 && run.border==2)
    // A long one: its head keeps the tint of what is planned until the time gone by fills it, and the level goes on under it.
    var long=block("l","Conectar pagos",9,12);long.active=true;long.countdown = .running(until:at(12))
    for minute in [9.02,9.5,10.5,11.9]{
        long.session=span(9,minute);view.update(PlannerState(mode:.day,anchor:at(0),now:at(minute),items:[long,block("k","Correos",13,13.5)],calendar:utc));let big=box("l"),level=big.worked.last?.maxY ?? 0
        // Colour never says more than what was worked: until that is as much as the place of its name, none.
        let gone=CGFloat((minute-9)/3)*(big.bounds.height+6)
        try checks.check("day: at \(minute) its colour is the time gone by (\(level) and \(gone))",gone<48 ? big.waiting && level==0:abs(level-gone)<=14)
        let things=big.lines.map{NSRect(x:$0.x,y:$0.top,width:10,height:$0.height)}+[big.pause as NSView?,big.end,big.extend,big.countdown].compactMap{$0}.filter{!$0.isHidden}.map(\.frame)
        try checks.check("day: at \(minute) the level crosses neither words, time nor buttons (\(level))",things.count>=5 && things.allSatisfy{level<=$0.minY+0.5 || level>=$0.maxY-0.5})
        try snapshot(view,folder.appendingPathComponent("largo-\(Int(minute*100)).png"))
    }
    // Two hours with tasks at the usual height: its level goes by its rows and cuts none.
    PlannerGeometry.airy=false
    let low=PlannerView(state:PlannerState(mode:.day,anchor:at(0),now:at(9),items:[],calendar:utc));low.frame=NSRect(x:0,y:0,width:900,height:820);let there=host(low);var crossed:[Int]=[]
    for minute in 1..<120{
        var two=block("w","Conectar pagos",9,11);two.active=true;two.session=span(9,9+Double(minute)/60);two.countdown = .running(until:at(11));two.parts=(0..<2).map{PlannerBlockPart(id:"w\($0)",title:"Página \($0)")}
        low.update(PlannerState(mode:.day,anchor:at(0),now:at(9+Double(minute)/60),items:[two],calendar:utc));let it=low.grid.itemViews["w"]!
        guard it.large else{crossed.append(-minute);continue}
        if let level=it.worked.last?.maxY,level<it.bounds.height-1,it.lines.contains(where:{level>$0.top+($0.isPart ? 2.6:0.6) && level<$0.top+$0.height-($0.isPart ? 2.6:0.6)}){crossed.append(minute)}
    }
    there.close();PlannerGeometry.airy=true
    try checks.check("day: two hours, its place on top and no row cut: \(crossed.prefix(8))",crossed.isEmpty)
    // Every length, running and not, in the day and in three days: it says when it is, and nothing crosses anything.
    for (mode,width) in [(PlannerMode.day,900),(.day,560),(.threeDays,1000)] as [(PlannerMode,CGFloat)]{for hours in [0.25,0.5,0.75,1,1.25,1.5,2,3]{for (running,title,tasks) in [(false,"Conectar pagos",0),(true,"Conectar pagos",0),(false,"Preparar los pedidos antes del viernes",2),(true,"Preparar los pedidos antes del viernes",2)]{
        var one=block("u",title,9,9+hours);one.parts=(0..<tasks).map{PlannerBlockPart(id:"p\($0)",title:"Página de planes con todos sus precios")};if running{one.active=true;one.session=span(9,9+hours/3);one.countdown = .running(until:at(9+hours))}
        let own=PlannerView(state:PlannerState(mode:mode,anchor:at(0),now:at(running ? 9+hours/3:8),items:[one],calendar:utc));own.frame=NSRect(x:0,y:0,width:width,height:790);let shown=host(own);defer{shown.close()}
        let it=own.grid.itemViews["u"]!,what="\(mode) \(Int(width)) \(hours) h \(running ? "en marcha":"") \(tasks)",words=it.lines.map{NSRect(x:$0.x,y:$0.top,width:PlannerText.width($0.text,$0.font),height:$0.height)}
        if it.bounds.height>=41 || tasks==0 && !(running && mode == .threeDays){try checks.check("day: it says when it is: \(what) \(it.lines.map(\.text))",it.lines.contains{$0.text.contains("9:00")})}
        let controls=[it.pause as NSView?,it.end,it.extend,it.countdown,it.play.map{$0 as NSView}].compactMap{$0}.filter{!$0.isHidden}.map{$0 === it.play ? $0.frame.insetBy(dx:0,dy:($0.frame.height-min($0.frame.height,it.bounds.height))/2):$0.frame},all=words+controls
        try checks.check("day: all of it inside: \(what)",all.allSatisfy{$0.minY >= -1 && $0.maxY<=it.bounds.height+1 && $0.maxX<=it.bounds.width})
        for (i,a) in all.enumerated(){for b in all.dropFirst(i+1){try checks.check("day: nothing over anything: \(what) \(a) \(b)",!a.insetBy(dx:1,dy:1).intersects(b.insetBy(dx:1,dy:1)))}}
        if running,let level=it.worked.last?.maxY,level<it.bounds.height-1{try checks.check("day: nor the level: \(what) \(level)",all.allSatisfy{level<=$0.minY+1 || level>=$0.maxY-1})}
    }}}
    // Something short put in a day of long blocks: the hours grow, and it stays where it was; ended early, nothing grows.
    var calm=PlannerState(mode:.day,anchor:at(0),now:at(10),items:[block("x","Conectar pagos",11,13)],calendar:utc)
    let day=PlannerView(state:calm);day.frame=NSRect(x:0,y:0,width:900,height:820);let still=host(day);defer{still.close()};day.scrollToOpening()
    func seen(_ id:String)->CGFloat{day.grid.itemViews[id]!.frame.minY-day.position}
    let usual=day.grid.geometry.hourHeight,place=day.grid.geometry.y(hour:19)-day.position
    calm.items.append(block("y","Correos",19,19.5));day.update(calm)
    try checks.check("day: the short one just made stays where it was put (\(place) and \(seen("y")))",day.grid.geometry.hourHeight>usual && abs(seen("y")-place)<6)
    // As the app goes to another day: first without its blocks, then with them. It opens where they begin, not at the shortest.
    let next=PlannerState(mode:.day,anchor:at(0,day:2),now:at(10),items:[],calendar:utc);day.update(next);var full=next
    full.items=[block("m","Conectar pagos",56.5,58),block("n","Correos",68,68.5)];day.update(full)
    try checks.check("day: another day opens where it begins (\(day.grid.geometry.hour(y:day.position+PlannerGeometry.topPadding)))",abs(day.grid.geometry.hour(y:day.position+PlannerGeometry.topPadding)-8)<0.2 && day.grid.geometry.hourHeight==PlannerGeometry.tallestHour)
    // Dragged to the edge, the hours go on.
    let from=day.position,edge=day.grid.convert(NSPoint(x:400,y:day.position+day.scroll.contentSize.height-6),to:nil)
    try checks.check("day: near the lower edge the hours go on",day.grid.scrollEdge(at:edge) && day.position>from && !day.grid.scrollEdge(at:day.grid.convert(NSPoint(x:400,y:day.position+200),to:nil)))
    // Taken where it already is, right by the edge: the hours stay until it goes on towards it, or away and back.
    day.scrollToOpening();day.grid.pressed={false}
    let taken=day.grid.itemViews["m"]!.frame,hold=NSPoint(x:taken.midX,y:0)
    func drag(_ dy:CGFloat){day.grid.mouseDragged(with:mouse(.leftMouseDragged,day.grid,NSPoint(x:hold.x,y:day.position+14+dy)))}
    day.position=taken.minY-6;let rest=day.position
    day.grid.mouseDown(with:mouse(.leftMouseDown,day.grid,NSPoint(x:hold.x,y:rest+14)));drag(6);drag(-6)
    try checks.check("day: what is first is moved a little and the hours stay (\(rest) and \(day.position))",day.position==rest)
    RunLoop.main.run(until:Date().addingTimeInterval(0.03));drag(-16);let went=day.position
    try checks.check("day: going on towards the edge they follow",went<rest)
    RunLoop.main.run(until:Date().addingTimeInterval(0.1))
    try checks.check("day: with the button up nobody said, they stop",day.position==went)
    day.grid.pressed={true};drag(-16);let once=day.position,limit=Date().addingTimeInterval(3)
    // By itself, with no other move of the pointer, however busy the Mac is.
    while day.position>once-30 && Date()<limit{RunLoop.main.run(until:Date().addingTimeInterval(0.02))}
    try checks.check("day: with the pointer still there they go on (\(went), \(once) and \(day.position))",day.position<=once-30)
    day.grid.mouseUp(with:mouse(.leftMouseUp,day.grid,NSPoint(x:hold.x,y:day.position-2)));let left=day.position
    RunLoop.main.run(until:Date().addingTimeInterval(0.1))
    try checks.check("day: let go, they stop",day.position==left)
    // The blocks of a day not read yet may take their time.
    let late=PlannerState(mode:.day,anchor:at(0,day:3),now:at(10),items:[],calendar:utc);day.update(late);RunLoop.main.run(until:Date().addingTimeInterval(1.6))
    var come=late;come.items=[block("m2","Conectar pagos",80.5,82),block("n2","Correos",92,92.5)];day.update(come)
    try checks.check("day: arriving late, it opens where it begins (\(day.grid.geometry.hour(y:day.position+PlannerGeometry.topPadding)))",abs(day.grid.geometry.hour(y:day.position+PlannerGeometry.topPadding)-8)<0.2)
    var ended=PlannerState(mode:.day,anchor:at(0),now:at(11.4),items:[block("x","Conectar pagos",11,13)],calendar:utc);ended.items[0].active=true;ended.items[0].session=span(11,11.4)
    day.update(PlannerState(mode:.day,anchor:at(0,day:1),now:at(10),items:[],calendar:utc));day.update(ended);let before=day.grid.geometry.hourHeight
    ended.items[0].active=false;ended.items[0].end=at(11.4);ended.items[0].realMinutes=24;day.update(ended)
    try checks.check("day: ending one early leaves the day as it was",day.grid.geometry.hourHeight==before)
}

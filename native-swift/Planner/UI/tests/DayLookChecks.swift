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
    for (id,said) in [("a","8:30 – 8:45 · 15 min"),("b","8:45 – 9:15 · 30 min"),("r","9:15 – 10:00"),("c","10:00 – 10:30"),("d","10:30 – 10:45"),("g","16:00 – 18:00")]{try checks.check("day: \(id) says when it is, in its place: \(texts(id))",texts(id).last==said && box(id).trailingShown==nil)}
    let run=box("r"),row=run.lines.map{NSRect(x:$0.x,y:$0.top,width:PlannerText.width($0.text,$0.font),height:$0.height)}
    try checks.check("day: a short block that runs is all of its colour, with its time and its buttons clear of its words",run.worked==[run.bounds] && [run.pause as NSView?,run.end,run.countdown].allSatisfy{v in v?.isHidden==false && run.bounds.contains(v!.frame) && row.allSatisfy{!$0.intersects(v!.frame)}})
    // A long one: its head is painted from the start, and the level goes on under it.
    var long=block("l","Conectar pagos",9,12);long.active=true;long.countdown = .running(until:at(12))
    for minute in [9.02,9.5,10.5,11.9]{
        long.session=span(9,minute);view.update(PlannerState(mode:.day,anchor:at(0),now:at(minute),items:[long,block("k","Correos",13,13.5)],calendar:utc));let big=box("l"),level=big.worked.last!.maxY
        let things=big.lines.map{NSRect(x:$0.x,y:$0.top,width:10,height:$0.height)}+[big.pause as NSView?,big.end,big.extend,big.countdown].compactMap{$0}.filter{!$0.isHidden}.map(\.frame)
        try checks.check("day: at \(minute) the level crosses neither words, time nor buttons (\(level))",things.count>=5 && things.allSatisfy{level<=$0.minY+0.5 || level>=$0.maxY-0.5})
        if minute==10.5{try snapshot(view,folder.appendingPathComponent("largo.png"))}
    }
}

import AppKit
@testable import PlannerUI

/// The week as it is really used: work done, one under way, what is left, other people's events, half hours and long titles.
func weekLookChecks(_ root:URL,_ checks:Checks)throws{
    let folder=root.appendingPathComponent("semana");try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    func block(_ id:String,_ title:String,_ a:Double,_ b:Double,_ day:Int,done:Bool=false)->PlannerItem{
        PlannerItem(id:id,kind:.block,title:title,start:at(a,day:day),end:at(b,day:day),depth:.deep,editable:true,session:done ? span(a,b,day:day):nil,realMinutes:done ? Int((b-a)*60):0,source:"Todoist",project:"Tienda")
    }
    func event(_ id:String,_ title:String,_ a:Double,_ b:Double,_ day:Int)->PlannerItem{PlannerItem(id:id,kind:.event,title:title,start:at(a,day:day),end:at(b,day:day),account:"Universidad")}
    var items=[block("l1","Correos",8,8.5,0,done:true),block("l2","Conectar pagos",9,11.5,0,done:true),event("l3","Clase de Historia de la Moda",12,13.5,0),block("l4","Práctica 4 de Danza",16,18,0,done:true),
        block("m1","Correos",8,8.5,1,done:true),block("m2","Página de planes",9,12,1,done:true),event("m3","Tutoría",15,16,1),block("m4","Llamar al gestor",17,17.5,1,done:true),
        block("x1","Correos",8,8.5,2,done:true),block("x2","Revisar fotos del otoño",12.5,13.5,2),event("x3","Reunión de la tienda",15,15.75,2),block("x4","Trabajo de Arte",16.5,18.5,2),
        block("j1","Correos",8,8.5,3),event("j2","Clase de Historia de la Moda",9,10.5,3),block("j3","Preparar los pedidos antes del viernes",11,12,3),block("j4","Práctica 4 de Danza",16,18,3),
        block("v1","Correos",8,8.5,4),block("v2","Conectar pagos",9,12,4),block("v3","Llamar al gestor",12.5,13,4),block("v4","Presentación de Estudio",16,17,4),
        block("s1","Recoger el pedido de la imprenta",10,11,5),event("s2","Obra de teatro",20,22,5),block("d1","Plan de la semana",18,18.5,6)]
    var running=block("x0","Correcciones de la web",10,12,2);running.active=true;running.session=span(10,11.7,day:2);items.append(running)
    let week=PlannerState(mode:.week,anchor:at(0),now:at(11.7,day:2),items:items,calendar:utc)
    let view=PlannerView(state:week);view.frame=NSRect(x:0,y:0,width:1180,height:820);let window=host(view)
    view.scroll(toHour:7.5)
    let grid=view.grid
    func texts(_ id:String)->[String]{grid.itemViews[id]!.lines.map(\.text)}
    try snapshot(view,folder.appendingPathComponent("semana.png"))
    // The hour is always in the same place: under the name; in one line, before it, and always written whole.
    func misplaced(_ box:PlannerItemView)->Bool{
        let lines=box.lines,hours=lines.indices.filter{lines[$0].role == .sub && lines[$0].text != "Tienda"},rows=Set(lines.map(\.top)).count
        return hours.contains{i in rows==1 ? i != 0 || lines[i].text.range(of:#"^\d+:\d\d$"#,options:.regularExpression)==nil:lines.indices.contains{$0 != i && lines[$0].top==lines[i].top} || i>0 && lines[i-1].role != .title}
    }
    try checks.check("week: the hour is in its place in every block: \(grid.itemViews.values.filter(misplaced).map{$0.lines.map(\.text)})",!grid.itemViews.values.contains(where:misplaced) && texts("j1")==["8:00","Correos"])
    try checks.check("week: whose it is, where there is a line to spare: \(texts("v2"))",texts("v2").joined(separator:" · ")=="Conectar pagos · 9:00 – 12:00 · Tienda")
    // Under way, or ended before its time, at any minute: the colour cuts no line for having one more.
    var cutLines:[String]=[]
    for length in [80,90,105]{for ended in [false,true]{for minute in 5..<length{
        var one=block("n","Conectar pagos",9,9+Double(length)/60,2);one.session=span(9,9+Double(minute)/60,day:2);if ended{one.finished=true;one.realMinutes=minute}else{one.active=true;one.countdown = .running(until:one.end)}
        var state=week;state.now=at(ended ? 20:9+Double(minute)/60,day:2);state.items=[one];view.update(state);let box=grid.itemViews["n"]!
        for edge in box.edges{for line in box.lines where line.top+0.6<edge.lowerBound && line.top+line.height-0.6>edge.upperBound{cutLines.append("\(length) \(ended) \(minute) \(line.text)")}}
    }}}
    // And the hours do not come and go while it runs: there from the first minute to the last, or never.
    for length in [60,80,120]{var seen=Set<Bool>()
        for minute in 5..<(length-3){
            var one=block("n","Correos",9,9+Double(length)/60,2);one.session=span(9,9+Double(minute)/60,day:2);one.active=true;one.countdown = .running(until:one.end)
            var state=week;state.now=at(9+Double(minute)/60,day:2);state.items=[one];view.update(state);seen.insert(texts("n").contains{$0.contains("9:00")})
        }
        try checks.check("week: \(length) min, the hours stay as they are: \(seen)",seen==[length>60])
    }
    view.update(week);try checks.check("week: the colour cuts no line, one more or not: \(cutLines.count) \(cutLines.prefix(4))",cutLines.isEmpty)
    let coming=grid.itemViews["x3"]!,over=grid.itemViews["l3"]!
    try checks.check("week: what others have to come is read before what is over",coming.titleColor==coming.palette.foreground && over.titleColor==over.palette.muted)
    try checks.check("week: thin outlines, but the one that runs",grid.itemViews["v2"]!.border==1 && grid.itemViews["x0"]!.border==2)
    view.select("v2");try checks.check("week: the chosen one has the thick one",grid.itemViews["v2"]!.border==2);view.select(nil)
    let all=items.map{($0.id,$0.title,texts($0.id))}
    let without=all.filter{ _,_,lines in !lines.contains{$0.range(of:#"\d:\d\d|\d h|\d min"#,options:.regularExpression) != nil}}
    // Only where the whole title already takes all the room there is.
    func full(_ id:String)->Bool{let box=grid.itemViews[id]!;return PlannerText.wrap(box.item.title,width:box.textWidth,font:box.titleFont).count>=Int((box.bounds.height-4)/box.titleLine)}
    try checks.check("week: every block says when it is or how long it took, unless its title fills it: \(without)",without.allSatisfy{full($0.0)})
    let cut=all.filter{$0.2.contains{$0.hasSuffix("…")}}
    try checks.check("week: no title is cut with room for it: \(cut)",cut.allSatisfy{id,title,_ in let box=grid.itemViews[id]!;return CGFloat(PlannerText.wrap(title,width:box.textWidth,font:box.titleFont).count)*box.titleLine>box.bounds.height-6})
    func whole(_ box:PlannerItemView,_ what:String)throws{
        try checks.check("week: every line inside its box: \(box.item.title)",box.lines.allSatisfy{$0.top>=0 && $0.top+$0.height<=box.bounds.height+1})
        for line in box.lines{try checks.check("week: and none runs over its side: \(what) \(line.text)",line.x+PlannerText.width(line.text,line.font)<=box.bounds.width-2)}
        // What shares a row keeps air between: the hour, then the title.
        for (a,b) in zip(box.lines,box.lines.dropFirst()) where a.top==b.top{try checks.check("week: the hour does not touch the title: \(what) \(a.text) \(b.text)",a.x+PlannerText.width(a.text,a.font)+4<=b.x)}
    }
    for box in grid.itemViews.values{try whole(box,box.item.id)}
    // The same, where it is hardest: narrow digits, a mark before the title, tasks inside, a quarter of an hour, and while it moves.
    var hard:[PlannerItem]=[]
    for (index,start) in [11.0,11.25,21.25,10.0].enumerated(){hard.append(block("h\(index)","Correos",start,start+0.5,index))}
    var failed=block("falla","Recoger el pedido de la imprenta",14,15,4);failed.writeStatus = .failed;hard.append(failed)
    var full=block("tareas","Conectar pagos",14,17,5);full.parts=[PlannerBlockPart(id:"p1",title:"Página de planes",done:false),PlannerBlockPart(id:"p2",title:"Correo de bienvenida",done:true)];hard.append(full)
    hard.append(block("cuarto","Correos",9,9.25,5));hard.append(block("mueve","Correos",9,9.5,6))
    var state=week;state.items=hard;view.update(state)
    grid.itemViews["mueve"]!.changing=true
    for box in grid.itemViews.values{try whole(box,box.item.id)}
    try snapshot(view,folder.appendingPathComponent("dificil.png"))
    for id in ["h0","h1","h2","h3","cuarto","mueve"]{try checks.check("week: it says when it is: \(id) \(texts(id))",texts(id).contains{$0.range(of:#"\d:\d\d"#,options:.regularExpression) != nil})}
    try checks.check("week: a block with tasks says when it is, under its name: \(texts("tareas"))",texts("tareas").contains{$0.hasPrefix("14:00 – 17:00") || $0.hasPrefix("14:00–17:00")})
    var going=full;going.active=true;going.session=span(14,14.5,day:5);state.now=at(14.5,day:5);state.items=[going,{var h=full;h.id="hora";h.start=at(9,day:3);h.end=at(10,day:3);return h}()];view.update(state)
    try checks.check("week: also while it runs, whole; and an hour with tasks says it before them: \(texts("tareas")) \(texts("hora"))",texts("tareas").contains{$0.hasPrefix("14:00") && $0.contains("17:00") && !$0.hasSuffix("…")} && texts("hora").contains{$0.contains("9:00")})
    state=week;state.items=hard;view.update(state);grid.itemViews["mueve"]!.changing=false;view.update(week)
    let g=grid.geometry
    try checks.check("week: a line between each two days, clear of the blocks",grid.dayLines.count==6 && grid.dayLines.allSatisfy{line in grid.placements.allSatisfy{!$0.frame.intersects(line)}})
    try checks.check("week: today's column stands out, only it",grid.todayColumn.map{$0.minX<=g.columnX(2) && $0.minX>=g.columnX(2)-g.gap && $0.maxX>=g.columnX(3)-g.gap && $0.maxX<=g.columnX(3)}==true)
    var past=week;past.anchor=at(0,day:-14);view.update(past);try checks.check("week: another week has no today",grid.todayColumn==nil)
    past=week;past.mode = .day;view.update(past);try checks.check("day: neither line nor column",grid.dayLines.isEmpty && grid.todayColumn==nil)
    window.close()
    // The narrowest window, as the jury saw it: nobody without an hour while its whole name leaves room for one.
    let tight=PlannerView(state:week);tight.frame=NSRect(x:0,y:0,width:820,height:560);let small=host(tight);defer{small.close()}
    var few=week;few.items=[block("a","Check email",8,8.5,3),event("b","Final project meeting",9.75,10.75,3),block("c","Pick up Samuel from school",10,11,5),block("d","Preparar pedidos",11,12,4),block("e","Family picnic",11,12,1)]
    tight.update(few)
    for id in ["a","b","c","d","e"]{let box=tight.grid.itemViews[id]!
        try checks.check("week: at 820 its hour is in its place, or not at all: \(box.lines.map(\.text))",!misplaced(box) && (id=="c" || !box.lines.contains{$0.text.hasSuffix("…")}));try whole(box,"820 "+id)}
    try checks.check("week: at 820 what has room says it",tight.grid.itemViews["e"]!.lines.contains{$0.text=="11:00–12:00"})
    try snapshot(tight,folder.appendingPathComponent("estrecha.png"))
    // Done until any minute, or with a mark before its name: the hour goes with the last word, whatever crosses them.
    var apart:[Int]=[]
    for minute in 15..<60{
        var one=block("d","Preparar pedidos",11,12,1,done:true);one.finished=true;one.session=span(11,11+Double(minute)/60,day:1);one.realMinutes=minute;few.items=[one];tight.update(few)
        let box=tight.grid.itemViews["d"]!,resting=box.restingLines,drawn=box.lines
        for i in resting.indices.dropFirst() where resting[i].top==resting[i-1].top && drawn[i].top != drawn[i-1].top{apart.append(minute)}
    }
    try checks.check("week: the hour never parts from the word it follows: \(apart)",apart.isEmpty)
    var marked=block("d","Preparar pedidos",11,12,1);marked.writeStatus = .failed;few.items=[marked];tight.update(few);try whole(tight.grid.itemViews["d"]!,"820 marca")
}

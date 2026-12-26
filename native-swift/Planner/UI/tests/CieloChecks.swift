import AppKit
@testable import PlannerUI

/// «Cielo» (docs/design-research/2026-12-21-cielo): the prototype's day and week drawn with its own data, and what it
/// must do: the level that never cuts a word, blocks that push each other live, free gaps and «Lo hice».
private func block(_ id:String,_ title:String,_ project:String,_ a:Double,_ b:Double,day:Int=0)->PlannerItem{
    PlannerItem(id:id,kind:.block,title:title,start:at(a,day:day),end:at(b,day:day),editable:true,project:project)
}
private func event(_ id:String,_ title:String,_ a:Double,_ b:Double)->PlannerItem{PlannerItem(id:id,kind:.event,title:title,start:at(a),end:at(b))}
private func worked(_ item:PlannerItem,_ pause:DateInterval?=nil)->PlannerItem{
    var item=item;item.session=DateInterval(start:item.start,end:item.end);item.pauses=pause.map{[$0]} ?? [];item.finished=true
    item.realMinutes=Int((item.end.timeIntervalSince(item.start)-(pause?.duration ?? 0))/60);return item
}
/// The prototype's day (`Cielo.dc.html`).
private let bd=block("bd","Repasar Obra de teatro","Universidad",8,9.25),daily=event("daily","Daily de Tienda",9.5,10),comer=event("comer","Comer",14,15)
private let danza=block("danza","Práctica 4 de Danza","Universidad",15.5,17),gestor=block("gestor","Llamar al gestor","Personal",17.5,18)
private let futbol=event("futbol","Fútbol",19,20.5),arte=block("arte","Trabajo de Arte","Universidad",21.25,22.75)
private func pagos(until end:Double=13,done:Set<String>=["k1"])->PlannerItem{
    var item=block("pagos","Conectar pagos","Tienda",10,end)
    item.parts=[("k1","Webhook de Stripe"),("k2","Página de planes"),("k3","Correo de bienvenida")].map{PlannerBlockPart(id:$0.0,title:$0.1,done:done.contains($0.0))}
    return item
}
private func running(at hour:Double)->PlannerItem{
    var item=pagos();item.active=true;item.session=span(10,hour);item.realMinutes=Int((hour-10)*60);item.countdown = .running(until:at(13));return item
}
private func day(_ hour:Double,_ items:[PlannerItem])->PlannerState{
    var state=PlannerState(mode:.day,anchor:at(0),now:at(hour),items:items,calendar:utc)
    state.deadlines=[PlannerDeadline(id:"e",title:"Práctica 3 de Danza",at:at(23+59/60.0))];return state
}
/// The planner in the prototype's window (1440 × 900).
private func planner(_ state:PlannerState,width:CGFloat=1068,height:CGFloat=820)->(PlannerView,NSWindow){
    let view=PlannerView(state:state);view.frame=NSRect(x:0,y:0,width:width,height:height);view.offersGaps=true;return (view,host(view))
}

func cieloChecks(_ root:URL,_ checks:Checks)throws{
    let folder=root.appendingPathComponent("cielo");try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    try lookChecks(folder,checks);try levelChecks(folder,checks);try pushChecks(folder,checks);try keyMoveChecks(checks);try gapChecks(folder,checks)
    try lowChecks(folder,checks);try joinChecks(folder,checks);try lateChecks(folder,checks);try shortChecks(folder,checks);try hourChecks(folder,checks);try finishedChecks(folder,checks)
}

private func lookChecks(_ folder:URL,_ checks:Checks)throws{
    let now=11.7,items=[worked(bd),daily,running(at:now),comer,danza,gestor,futbol,arte]
    let (view,window)=planner(day(now,items)),grid=view.grid
    let live=grid.itemViews["pagos"]!
    try checks.check("8:00–24:00 fills the height, opened at 8:00",grid.geometry.hourHeight==49.75 && abs(view.position-(grid.geometry.y(hour:8)-12))<0.5)
    try checks.check("each block says what it is",["bd":.done,"daily":.event,"pagos":.running,"danza":.planned].allSatisfy{(id:String,look:PlannerItemView.Look) in grid.itemViews[id]!.look==look})
    try checks.check("the running block counts down and offers its three pills",live.large && live.countdown?.text=="1:18:00" && [live.extend,live.pause,live.end].allSatisfy{$0?.isHidden==false} && live.play!.isHidden)
    view.tick(at(now).addingTimeInterval(3))
    try checks.check("a second later only its countdown moved",live.countdown?.text=="1:17:57")
    var asked:[String]=[];view.onExtend={asked.append("+"+$0)};view.onPause={asked.append("p"+$0)};view.onFinish={asked.append("f"+$0)};view.onToggleBlockTask={asked.append($0+$1+"\($2)")}
    live.extend!.performClick(nil);live.pause!.performClick(nil);live.end!.performClick(nil)
    let row=live.lines.first{$0.role == .part("k2",done:false)}!,circle=live.convert(NSPoint(x:row.x-18,y:row.top+row.height/2),to:grid)
    grid.mouseDown(with:mouse(.leftMouseDown,grid,circle));grid.mouseUp(with:mouse(.leftMouseUp,grid,circle))
    try checks.check("pills and a task's circle ask for their own thing, without opening the card",asked==["+pagos","ppagos","fpagos","pagosk2false"] && view.selectedID==nil)
    try snapshot(view,folder.appendingPathComponent("dia.png"))
    // The whole day passed with nothing measured, then measured.
    let raw=[bd,daily,pagos(),comer,danza,gestor,futbol,arte]
    view.update(day(20.7,raw))
    var claimed:[String]=[];view.onDidIt={claimed.append($0)}
    grid.itemViews["danza"]!.didIt!.performClick(nil)
    try checks.check("a past block with nothing measured offers «Lo hice»; one still to come and an event do not",claimed==["danza"]
        && grid.itemViews["arte"]!.didIt!.isHidden && grid.itemViews["futbol"]!.didIt==nil && grid.itemViews["bd"]!.accessibilityCustomActions()?.contains{$0.name=="Lo hice"}==true)
    try snapshot(view,folder.appendingPathComponent("sin-medir.png"))
    // And another hour, said before the click: beside it only while the whole title fits, always in the menu and for VoiceOver.
    func offered(_ item:PlannerItem,_ hour:Double)->PlannerItem{var item=item;item.moveTo=at(hour);return item}
    var long=offered(gestor,20.75);long.title="Llamar al gestor para revisar la declaración trimestral y las facturas pendientes de los dos proyectos de este otoño"
    let left=[offered(bd,24+8),daily,pagos(),comer,offered(danza,20.75),long,futbol,arte]
    view.update(day(20.7,left))
    var moved:[(String,Date)]=[];view.onMoveLater={moved.append(($0,$1))}
    let ask=grid.itemViews["danza"]!,crowded=grid.itemViews["gestor"]!
    ask.move!.performClick(nil)
    func says(_ id:String,_ text:String)->Bool{grid.itemViews[id]!.accessibilityCustomActions()?.contains{$0.name==text}==true && grid.contextMenu(for:grid.itemViews[id]!.item).items.contains{$0.title==text}}
    try checks.check("a past block says the hour it can go to, beside «Lo hice»",ask.move!.title=="Mover a 20:45" && ask.move!.frame.maxX<ask.didIt!.frame.minX && moved.map(\.0)==["danza"] && moved.first?.1==at(20.75)
        && grid.itemViews["bd"]!.move!.title=="Mover a mañana" && says("bd","Mover a mañana a las 8:00"))
    try checks.check("a title is never cut for it: the menu and VoiceOver have it (\(crowded.lines.map(\.text)) \(crowded.move?.isHidden != false) \(crowded.didIt!.frame) of \(crowded.bounds), \(ask.lines.map(\.text)))",crowded.move?.isHidden != false && !crowded.didIt!.isHidden && says("gestor","Mover a 20:45") && ask.lines[0].text==danza.title
        && ["danza","gestor"].allSatisfy{let box=grid.itemViews[$0]!;return box.bounds.contains(box.didIt!.frame)} && !says("arte","Mover a 20:45"))
    try snapshot(view,folder.appendingPathComponent("mover.png"))
    // Its block gone, the second click of a double one falls on the hour it left.
    let hole=NSPoint(x:grid.itemViews["danza"]!.frame.midX,y:grid.itemViews["danza"]!.frame.midY)
    func press(_ clicks:Int){grid.mouseDown(with:mouse(.leftMouseDown,grid,hole,clicks:clicks));grid.mouseUp(with:mouse(.leftMouseUp,grid,hole,clicks:clicks))}
    view.update(day(20.7,left.filter{$0.id != "danza"}));press(2)
    try checks.check("a double click on it drafts nothing where it was",grid.draft==nil)
    press(1);press(2)
    try checks.check("and the next double click there does, as always",grid.draft != nil)
    grid.cancel();view.update(day(20.7,left))
    let (narrow,narrowWindow)=planner(day(20.7,left),width:420)
    try checks.check("in a narrow window «Lo hice» stays and moving is in the menu",narrow.grid.itemViews["danza"]!.didIt!.isHidden==false && narrow.grid.itemViews["danza"]!.move!.isHidden)
    try snapshot(narrow,folder.appendingPathComponent("mover-estrecho.png"));narrowWindow.close()
    var other=day(20.7,left);other.now=at(20.7,day:1);other.items=[offered(danza,24+20.75)];view.update(other)
    try checks.check("from another day, it says which day",grid.itemViews["danza"]!.move!.title=="Mover a hoy 20:45")
    var claimedBlock=worked(danza);claimedBlock.manual=true
    view.update(day(20.7,[bd,daily,pagos(),comer,claimedBlock,gestor,futbol,arte]))
    try checks.check("once claimed it is worked time said «a mano», and it flashes",grid.itemViews["danza"]!.lines.contains{$0.text.contains("1 h 30 · a mano")} && grid.itemViews["danza"]!.flashes==1
        && grid.itemViews["danza"]!.accessibilityLabel()?.contains("apuntado a mano")==true && grid.itemViews["bd"]!.flashes==0)
    view.update(day(23.17,[worked(bd),daily,worked(pagos(done:["k1","k2","k3"])),comer,worked(danza,span(16.5,16.7)),worked(gestor),futbol,worked(arte)]))
    let finishedDance = grid.itemViews["danza"]!
    try checks.check("a pause stays visible beside a continuous fill and is excluded from work",
        finishedDance.worked.count == 1 && finishedDance.placement.pauses.map(\.minutes) == [12]
            && finishedDance.lines.contains { $0.text.contains("1 h 18") })
    try snapshot(view,folder.appendingPathComponent("dia-terminado.png"))
    window.close()

    var week=PlannerState(mode:.week,anchor:at(0),now:at(23.9,day:6),calendar:utc)
    let plan:[[(Double,Double,String)]]=[[(8.5,11.5,"Práctica 3 de Danza"),(12,13.5,"Correos"),(16,18.5,"Trabajo de Arte"),(21,22,"Repaso")],[(9,13,"Conectar pagos"),(15.5,17,"Práctica 3 de Danza"),(17.5,19,"Correos")],
        [(8,9.5,"Repaso"),(10,12.5,"Página de planes"),(15,19.5,"Trabajo de Arte")],[(10,13.5,"Presentación"),(16.5,18,"Práctica 3 de Danza"),(20,23,"Conectar pagos")],
        [(8.5,12,"Trabajo de Arte"),(12.5,14,"Correos"),(16,17.5,"Presentación")],[(11,13,"Ideas para el blog"),(18,20.5,"Deep Work")],[(17,19,"Repaso"),(21,22.5,"Plan de la semana")]]
    for (index,blocks) in plan.enumerated(){for (a,b,title) in blocks{week.items.append(worked(block("\(index)-\(a)",title,"",a,b,day:index)))}}
    let (seven,weekWindow)=planner(week,width:1440,height:730)
    try snapshot(seven,folder.appendingPathComponent("semana.png"))
    try checks.check("the week's columns share the width with the prototype's margins",seven.grid.geometry.columnX(0)==48 && abs(seven.grid.geometry.right-1392)<0.5 && seven.grid.geometry.gap==12)
    try checks.check("its days say which one is today, also to VoiceOver",(seven.header.accessibilityLabel() ?? "").components(separatedBy:", hoy").count==2)
    let read=seven.grid.hourLabels
    try checks.check("the week says its hours, every other one, and a line at each crosses the seven days",
        read.contains{$0.hour==10} && read.allSatisfy{$0.hour%2==0 && $0.rect.minX>=0 && $0.rect.maxX<seven.grid.geometry.columnX(0)}
        && seven.grid.weekLines.count==12 && seven.grid.weekLines.allSatisfy{abs($0.maxX-seven.grid.geometry.right)<0.5} && view.grid.weekLines.isEmpty)
    weekWindow.close()
}

/// The level goes down through title, project and tasks: at every minute no line is cut and none is lost.
private func levelChecks(_ folder:URL,_ checks:Checks)throws{
    let (view,window)=planner(day(10.1,[running(at:10.1)]))
    var cut:[String]=[],lost=0
    for minute in 1..<180{
        let hour=10+Double(minute)/60
        view.update(day(hour,[running(at:hour)]))
        let item=view.grid.itemViews["pagos"]!,level=item.worked.last?.maxY ?? 0,lines=item.lines
        if lines.count != 5{lost+=1}
        // A hair (half a point) of leading is not a letter.
        for line in lines where line.top+(line.isPart ? 2.6:0.6)<level && line.top+line.height-(line.isPart ? 2.6:0.6)>level{cut.append("\(minute):\(line.text)")}
        for (a,b) in zip(lines,lines.dropFirst()) where b.top<a.top+a.height-8{cut.append("\(minute):\(b.text) over \(a.text)")}
    }
    try checks.check("the level never cuts a line \(cut.prefix(6))",cut.isEmpty)
    try checks.check("and every line stays inside the block",lost==0)
    window.close()
}

/// ⌃⌥ and an arrow move the selected block as Calendar does, with the day stepping aside as when it is dragged.
private func keyMoveChecks(_ checks:Checks)throws{
    let items=[worked(bd),daily,running(at:11.7),comer,danza,gestor,futbol,arte]
    let (view,window)=planner(day(11.7,items)),grid=view.grid
    var alone:[String]=[],plans:[PlannerRearrangement]=[]
    view.onChangeBlock={id,_,_ in alone.append(id)};view.onRearrange={plans.append($0)}
    func hours(_ id:String)->[Double]{let i=grid.itemViews[id]!.item;return [i.start.timeIntervalSince(at(0))/3600,i.end.timeIntervalSince(at(0))/3600]}
    func press(_ code:UInt16,_ flags:NSEvent.ModifierFlags=[.control,.option])->Bool{grid.handleKey(key(code,flags:flags,window:window))}
    grid.select("danza",grip:false)
    try checks.check("⌃⌥↓ moves the block a quarter later and keeps it selected",press(125) && hours("danza")==[15.75,17.25] && alone==["danza"] && plans.isEmpty && view.selectedID=="danza")
    try checks.check("⌃⌥↑ brings it back",press(126) && hours("danza")==[15.5,17] && alone==["danza","danza"])
    for _ in 0..<3{_=press(125)}
    try checks.check("against the next block, that one steps aside",hours("danza")==[16.25,17.75] && hours("gestor")==[17.75,18.25] && plans.count==1)
    view.update(day(11.7,items));grid.select("arte",grip:false)
    for _ in 0..<3{_=press(126)}
    try checks.check("earlier until it touches the match",hours("arte")==[20.5,22] && hours("futbol")==[19,20.5])
    try checks.check("…and once more goes past it, which never moves",press(126) && hours("arte")==[17.5,19] && hours("futbol")==[19,20.5])
    try checks.check("…and down again to the other side",press(125) && hours("arte")==[20.5,22] && hours("futbol")==[19,20.5])
    view.update(day(11.7,items));grid.select("danza",grip:false)
    var pasted:[Date]=[];view.canPaste={true};view.onPaste={pasted.append($0)}
    (view.blockMenu().items.first{$0.title=="Pegar"} as! PlannerMenuItem).run()
    try checks.check("from the menu bar «Pegar» goes after the chosen block",pasted==[at(17)])
    let moves=view.blockMenu().items.first{$0.title=="Mover"}!.submenu!.items.filter{!$0.isSeparatorItem}
    try checks.check("the menu says each way of moving it with its keys [\(moves.map(\.title))]",moves.map(\.title)==["15 minutos antes","15 minutos después","Al día anterior","Al día siguiente","Alargar 15 minutos","Acortar 15 minutos"]
        && moves[1].keyEquivalentModifierMask==[.control,.option] && !moves[3].isEnabled && moves[4].keyEquivalentModifierMask == .option)
    (moves[1] as! PlannerMenuItem).run();(moves[4] as! PlannerMenuItem).run()
    try checks.check("…and does it",hours("danza")==[15.75,17.5])
    view.update(day(11.7,items));grid.select("futbol",grip:false);alone=[];plans=[]
    try checks.check("someone else's event does not move",!press(125) && !press(124) && hours("futbol")==[19,20.5])
    grid.select("danza",grip:false)
    try checks.check("a day out of view is not reached",!press(124) && hours("danza")==[15.5,17] && alone.isEmpty)
    let held=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.control,.option],timestamp:0,windowNumber:window.windowNumber,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:true,keyCode:125)!
    try checks.check("held down it does not run away",grid.handleKey(held) && hours("danza")==[15.5,17] && alone.isEmpty)
    let late=block("tarde","Leer","",22.5,24);view.update(day(23.9,[late]));grid.select("tarde",grip:false);alone=[];plans=[]
    try checks.check("the end of the day is the end of the way",press(125) && hours("tarde")==[22.5,24] && alone.isEmpty && plans.isEmpty)
    var week=day(11.7,items);week.mode = .week;view.update(week);grid.select("danza",grip:false)
    let there=grid.geometry.dayIndex(at(15.5,day:1)) != nil,arrow:UInt16=there ? 124:123,to=there ? 24.0:-24
    try checks.check("in the week ⌃⌥→ and ⌃⌥← take it to the next day and back, same hours",
        press(arrow) && hours("danza")==[15.5+to,17+to] && press(there ? 123:124) && hours("danza")==[15.5,17])
    window.close()
}

/// Moving and stretching push the own planned blocks, live and with one report; meetings and worked time stay.
private func pushChecks(_ folder:URL,_ checks:Checks)throws{
    let items=[worked(bd),daily,running(at:11.7),comer,danza,gestor,futbol,arte]
    let (view,window)=planner(day(11.7,items)),grid=view.grid
    var alone:[String]=[],plans:[PlannerRearrangement]=[]
    view.onChangeBlock={id,_,_ in alone.append(id)};view.onRearrange={plans.append($0)}
    func drag(_ id:String,by hours:Double,edge:Bool=false,drop:Bool=true){
        let f=grid.itemViews[id]!.frame,from=NSPoint(x:f.minX+200,y:edge ? f.maxY-2:f.minY+10),to=NSPoint(x:from.x,y:from.y+CGFloat(hours)*grid.geometry.hourHeight)
        grid.mouseDown(with:mouse(.leftMouseDown,grid,from));grid.mouseDragged(with:mouse(.leftMouseDragged,grid,to))
        if drop{grid.mouseUp(with:mouse(.leftMouseUp,grid,to))}
    }
    func hours(_ id:String)->[Double]{let i=grid.itemViews[id]!.item;return [i.start.timeIntervalSince(at(0))/3600,i.end.timeIntervalSince(at(0))/3600]}
    drag("danza",by:1.25,drop:false)
    try checks.check("while it moves, the next block is already out of the way",hours("danza")==[16.75,18.25] && hours("gestor")==[18.25,18.75] && hours("futbol")==[19,20.5] && plans.isEmpty)
    try checks.check("hours and lines show while something is being placed",grid.placing && grid.hourLabels.contains{$0.hour==15})
    try snapshot(view,folder.appendingPathComponent("arrastrar.png"))
    grid.cancel()
    try checks.check("esc puts everything back",hours("danza")==[15.5,17] && hours("gestor")==[17.5,18] && plans.isEmpty && alone.isEmpty)
    drag("danza",by:1.25)
    try checks.check("the drop reports the block and the one it pushed, once",alone.isEmpty && plans==[PlannerRearrangement(block:.init(id:"danza",start:at(16.75),end:at(18.25)),pushed:[.init(id:"gestor",start:at(18.25),end:at(18.75))])])
    view.update(day(11.7,items));drag("danza",by:0.25)
    try checks.check("moved into free time it pushes nobody",alone==["danza"] && plans.count==1)
    view.update(day(11.7,items));drag("danza",by:0.75,edge:true)
    try checks.check("stretching pushes too",plans.last?.block == .init(id:"danza",start:at(15.5),end:at(17.75)) && plans.last?.pushed==[.init(id:"gestor",start:at(17.75),end:at(18.25))])
    view.update(day(11.7,items));drag("danza",by:6.5,drop:false)
    try checks.check("what no longer fits is told before letting go",grid.rearrangement?.overflow==["arte"] && grid.itemViews["arte"]!.trailing=="No cabe: se queda")
    grid.cancel()
    view.update(day(20.7,[bd,daily,pagos(),comer,danza,gestor,futbol,arte]));alone=[];plans=[]
    drag("bd",by:0.5)
    try checks.check("correcting a past block pushes nothing",alone==["bd"] && plans.isEmpty)
    var shared=gestor;shared.guests=true
    view.update(day(11.7,[danza,shared,futbol,arte]));alone=[];plans=[]
    drag("danza",by:1.25)
    try checks.check("a block with guests is not pushed: the moved one goes to the next place it fits, after the match",hours("gestor")==[17.5,18] && hours("danza").first==20.5 && !plans.contains{$0.pushed.contains{$0.id=="gestor"}})
    // A meeting that arrives over a block marks it and moves nothing; «Reajustar» is the caller's, with the same rule.
    var hit=danza;hit.clash=true
    let state=day(11.7,[hit,event("nueva","Reunión",16,17),gestor,futbol,arte])
    view.update(state)
    var readjusted:[String]=[];view.onReadjust={readjusted.append($0)}
    let marked=grid.itemViews["danza"]!;marked.didIt!.performClick(nil)
    try checks.check("a clash is marked with «Reajustar» and stays where it was",marked.didIt!.title=="Reajustar" && readjusted==["danza"] && hours("danza")==[15.5,17])
    try snapshot(view,folder.appendingPathComponent("choque.png"))
    let plan=state.pushed("danza")
    try checks.check("«Reajustar» puts it after the meeting and pushes the rest",plan?.block == .init(id:"danza",start:at(17),end:at(18.5)) && plan?.pushed.map(\.id)==["gestor"] && plan?.pushed.first?.start==at(18.5))
    window.close()
}

private func gapChecks(_ folder:URL,_ checks:Checks)throws{
    let items=[worked(bd),daily,running(at:11.7),comer,danza,gestor,futbol,arte]
    let (view,window)=planner(day(11.7,items)),grid=view.grid
    var asked:[DateInterval]=[],cancelled=0;view.onGap={asked.append($0)};view.onPickCancel={cancelled+=1}
    func point(_ hour:Double)->NSPoint{NSPoint(x:grid.geometry.columnX(0)+300,y:grid.geometry.y(hour:hour))}
    func click(_ hour:Double,_ clicks:Int=1){grid.mouseDown(with:mouse(.leftMouseDown,grid,point(hour),clicks:clicks));grid.mouseUp(with:mouse(.leftMouseUp,grid,point(hour),clicks:clicks))}
    try checks.check("free time ahead, half an hour or longer",grid.gaps==[span(13,14),span(15,15.5),span(17,17.5),span(18,19),span(20.5,21.25),span(22.75,24)])
    grid.hover(at:point(13.4))
    try checks.check("the pointer finds a gap, never a past one",grid.hoveredGap==span(13,14) && grid.gap(at:point(9.4))==nil)
    try snapshot(view,folder.appendingPathComponent("hueco.png"))
    grid.select("arte");click(13.4)
    try checks.check("the first click only puts away the selection",asked.isEmpty && view.selectedID==nil)
    click(13.4)
    try checks.check("a click asks what goes in that gap",asked==[span(13,14)] && view.state.slot(after:at(13))==span(13,14) && view.state.slot(after:at(14))==span(15,15.5))
    view.picking=span(13,14)
    try snapshot(view,folder.appendingPathComponent("eligiendo.png"))
    try checks.check("esc leaves the question",view.handleKey(key(53,window:window)) && cancelled==1)
    view.picking=nil;click(13.4,2)
    try checks.check("a double click still drafts a block",grid.draft?.start==at(13.25))
    grid.cancel();window.close()
}

/// Half an hour or less: the words clear the outline whatever the height, and the box still says its true hours.
private func lowChecks(_ folder:URL,_ checks:Checks)throws{
    var brief=pagos(until:10.5);brief.active=true;brief.parts[1].active=true;brief.title="Revisar la portada"
    let items=[brief,block("a","PR de pasarela-pago","Tienda",12,12.5),block("b","Llamada con Bazar","Bazar",13,13.5),block("c","Cita","Personal",14,14.25),worked(block("d","Página de pagos","Tienda",8.5,9))]
    for height in [640,820,1100] as [CGFloat]{for mode in [PlannerMode.day,.threeDays]{
        var state=day(10.2,items);state.mode=mode
        let (view,window)=planner(state,height:height),grid=view.grid
        for id in ["pagos","a","b","c","d"]{
            let box=grid.itemViews[id]!,line=box.lines[0],size=(line.text as NSString).boundingRect(with:NSSize(width:900,height:100),options:[.usesDeviceMetrics],attributes:[.font:line.font])
            let natural=line.font.ascender-line.font.descender+line.font.leading,base=line.top+(line.height-natural)/2+line.font.ascender,top=base-size.maxY,bottom=base-size.minY
            try checks.check("low \(id) \(mode) \(Int(height)): its words clear the outline, centred [\(box.bounds.height): \(top)–\(bottom)]",
                top>=box.border+1 && bottom<=box.bounds.height-box.border-0.5 && abs(line.top+line.height/2-box.bounds.height/2)<0.6)
        }
        let geometry=grid.geometry
        try checks.check("low: half an hour is half an hour tall",abs(grid.itemViews["a"]!.frame.height-max(18,geometry.hourHeight/2-geometry.air))<0.01)
        try checks.check("low: a running title is whole; «Ahora» only beside it",grid.itemViews["pagos"]!.lines[0].text=="Revisar la portada")
        try snapshot(view,folder.appendingPathComponent("bajos-\(mode)-\(Int(height)).png"));window.close()
    }}
    // The week: now's line starts after its hour.
    var state=day(13.5,items);state.mode = .week
    state.anchor=state.now
    let monday=utc.dateInterval(of:.weekOfYear,for:state.now)!.start;state.now=monday.addingTimeInterval(11.5*3600)
    let (view,window)=planner(state,width:1440)
    try checks.check("week: now's line never runs under its hour",view.grid.nowLine.flatMap{line in view.grid.nowLabel.map{$0.rect.maxX+2<=line.minX}}==true)
    try checks.check("week: its hour keeps off the window's edge",view.grid.nowLabel.map{$0.rect.minX>=4}==true)
    try snapshot(view,folder.appendingPathComponent("semana-ahora.png"));window.close()
}

private func joinChecks(_ folder:URL,_ checks:Checks)throws{
    let link="https://meet.google.com/abc-defg-hij"
    var meeting=event("meet","Reunión Tienda",12,12.5),own=running(at:11.95);meeting.joinURL=link
    let (view,window)=planner(day(11.95,[own,meeting,comer])),grid=view.grid
    var opened:[String]=[];view.onJoinMeet={opened.append($0)}
    let box=grid.itemViews["meet"]!
    try checks.check("join: only the meeting that can be joined offers it, and nothing opens alone",box.join?.isHidden==false && grid.itemViews["comer"]!.join!.isHidden && opened.isEmpty)
    let inside=box.join!.convert(NSPoint(x:20,y:box.join!.bounds.midY),to:nil)
    try checks.check("join: the click lands on the button, inside the box and off the words",window.contentView!.hitTest(window.contentView!.superview!.convert(inside,from:nil))===box.join
        && box.bounds.contains(box.join!.frame) && box.lines.allSatisfy{$0.x+PlannerText.width($0.text,$0.font)<=box.join!.frame.minX})
    box.join!.performClick(nil)
    try checks.check("join: one click opens its link",opened==[link] && view.selectedID==nil)
    // An own meeting under way keeps its pills.
    own=running(at:11.7);own.joinURL=link;view.update(day(11.7,[own,comer]))
    let live=grid.itemViews["pagos"]!
    try checks.check("join: on the running block it covers neither its time nor its pills",[live.countdown,live.extend,live.pause,live.end].allSatisfy{$0!.isHidden==false && !$0!.frame.intersects(live.join!.frame)})
    try snapshot(view,folder.appendingPathComponent("unirse-en-marcha.png"))
    // In a short meeting it is drawn inside too, and it is itself again in a long one.
    for minutes in [15,30,45,15]{
        var short=event("corta","Reunión con el equipo",12,12+Double(minutes)/60);short.joinURL=link;view.update(day(11.9,[short]))
        let box=grid.itemViews["corta"]!,join=box.join!
        try checks.check("join: \(minutes) min, drawn inside \(join.frame) of \(box.bounds), \(join.intrinsicContentSize.height) tall",!join.isHidden && box.bounds.contains(join.frame) && join.intrinsicContentSize.height<=join.frame.height
            && (join.intrinsicContentSize.height==24)==(minutes==45) && box.lines.allSatisfy{$0.x+PlannerText.width($0.text,$0.font)<=join.frame.minX})
        try snapshot(view,folder.appendingPathComponent("unirse-\(minutes).png"))
    }
    // Nor out of an own quarter of an hour, wherever the level is.
    for minute in 1...14{
        let to=12+Double(minute)/60;var item=block("propia","Reunión con el equipo","Tienda",12,12.25);item.active=true;item.session=span(12,to);item.countdown = .running(until:at(12.25));item.joinURL=link
        view.update(day(to,[item]));let box=grid.itemViews["propia"]!,join=box.join!
        try checks.check("join: an own quarter at minute \(minute), inside \(join.frame) of \(box.bounds)",!join.isHidden && box.bounds.contains(join.frame) && join.intrinsicContentSize.height<=join.frame.height)
    }
    window.close()
}

/// A running block of one row, wherever its work began or its level is: time, title and pills stand whole on one ground.
private func lateChecks(_ folder:URL,_ checks:Checks)throws{
    func late(_ from:Double,_ to:Double)->PlannerItem{
        var item=block("late","Conectar pagos","",14.5,15.9);item.project=nil;item.active=true;item.session=span(from,to)
        item.countdown = .running(until:at(to-1/60.0));return item
    }
    let (view,window)=planner(day(15.9,[late(15,15.9)])),grid=view.grid
    let begun:[(Double,Double)]=(0...7).map{(14.5+Double($0)*0.1,15.9)},level:[(Double,Double)]=(1...10).map{(14.5,14.5+Double($0)*0.1)}
    for (from,to) in begun+level{
        view.update(day(to,[late(from,to)]))
        let box=grid.itemViews["late"]!,title=box.lines[0]
        let words=NSRect(x:title.x,y:title.top,width:10,height:title.height)
        let rects:[NSRect]=[box.countdown!.frame,box.pause!.frame,box.end!.frame,words],edges=box.edges
        func whole(_ rect:NSRect)->Bool{box.bounds.contains(rect) && edges.allSatisfy{rect.maxY<=$0.lowerBound+0.6 || rect.minY>=$0.upperBound-0.6}}
        try checks.check("late \(from)–\(to): the level cuts neither the time, the title nor a pill \(rects.map{"\($0.minY)–\($0.maxY)"}) \(edges)",box.smallPills && rects.allSatisfy(whole))
    }
    view.update(day(15.9,[late(15,15.9)]))
    try snapshot(view,folder.appendingPathComponent("empezado-tarde.png"));window.close()
}

/// Short blocks: a quarter of an hour done is one whole colour, and three quarters running keep their controls inside,
/// uncut and in an ink that shows on the work under them.
private func shortChecks(_ folder:URL,_ checks:Checks)throws{
    let hours=[8.25,11.25,13.25,16.25,19.25,22.25]
    var quarters=hours.map{worked(block("q\($0)","Enviar la factura","Tienda",$0,$0+0.25))}
    quarters[1].session=span(11.25,11.4)
    let (view,window)=planner(day(23,quarters)),grid=view.grid
    for hour in hours{let box=grid.itemViews["q\(hour)"]!
        try checks.check("a quarter done at \(hour) is one colour, words and all: \(box.worked)",box.look == .done && box.worked==[box.bounds] && box.edges.isEmpty)}
    try snapshot(view,folder.appendingPathComponent("cuartos-hechos.png"))
    // Done before its hour: its place stays empty, and the work is drawn where it was.
    var early=worked(block("antes","Enviar la factura","Tienda",17,17.25));early.session=span(15,15.2)
    view.update(day(23,[early]))
    let away=grid.itemViews["antes"]!
    try checks.check("a quarter done before its hour is not painted at it: \(away.worked)",away.look == .done && away.worked.isEmpty)
    for start in [8.5,14.5,21.5]{
        for step in 1...14{
            let to=start+Double(step)*0.05
            var item=block("corto","Preparar la demo","Tienda",start,start+0.75);item.active=true;item.session=span(start,to);item.countdown = .running(until:at(start+0.75))
            view.update(day(to,[item]))
            let box=grid.itemViews["corto"]!,pills=[box.pause!,box.end!],title=box.lines[0],level=box.worked.last!.maxY
            // What is drawn, not only the frame: the button's own height, and the band its words take.
            func words(_ pill:PlannerPill)->Bool{box.edges.allSatisfy{pill.frame.midY+5<=$0.lowerBound || pill.frame.midY-5>=$0.upperBound}}
            try checks.check("45 min from \(start) at \(to): pills drawn inside, words uncut \(pills.map(\.frame)) level \(level) of \(box.bounds.height)",
                box.smallPills && pills.allSatisfy{box.bounds.contains($0.frame) && $0.intrinsicContentSize.height<=$0.frame.height && words($0)})
            try checks.check("45 min from \(start) at \(to): the level does not cut the title \(title.top)–\(title.top+title.height), level \(level)",
                box.edges.allSatisfy{title.top+title.height<=$0.lowerBound+0.6 || title.top>=$0.upperBound-0.6} && title.top>=(-5) && title.top+title.height<=box.bounds.height+1)
            let light=box.pause!.frame.midY<level && PlannerPalette.ink(on:box.hour(box.pause!.frame.midY))==Theme.black
            try checks.check("45 min from \(start) at \(to): both pills are dark on light work and white on black",pills.allSatisfy{($0.effectiveAppearance.bestMatch(from:[.aqua,.darkAqua]) == .aqua)==light})
            if step==7||step==8||step==13{try snapshot(view,folder.appendingPathComponent("corto-\(Int(start))-\(step).png"))}
        }
    }
    // «Unirse» stays where it is, whole, wherever the level is.
    var heights:[CGFloat]=[]
    for to in [14.55,14.9,15.2]{
        var item=block("meet","Repasar","Tienda",14.5,15.25);item.active=true;item.session=span(14.5,to);item.countdown = .running(until:at(15.25));item.joinURL="https://meet.example.com/a"
        view.update(day(to,[item]));let box=grid.itemViews["meet"]!
        heights.append(box.join!.intrinsicContentSize.height)
        try checks.check("«Unirse» inside at \(to): \(box.join!.frame)",box.join!.isHidden==false && box.bounds.contains(box.join!.frame) && box.join!.frame.maxX<=box.pause!.frame.minX)
    }
    try checks.check("«Unirse» keeps its size: the level goes under it \(heights)",Set(heights).count==1)
    // «Mover a…» and «Lo hice» in a short one that went by: drawn inside, apart, and clear of the title.
    for minutes in [15,30,45]{
        var item=block("corto","Llamar al gestor","Personal",17,17+Double(minutes)/60);item.moveTo=at(20.75)
        view.update(day(20.7,[item]));let box=grid.itemViews["corto"]!,pills=[box.didIt!,box.move!],title=box.lines[0]
        try checks.check("\(minutes) min gone by: «Mover» drawn inside \(pills.map(\.frame)) of \(box.bounds)",
            pills.allSatisfy{!$0.isHidden && box.bounds.contains($0.frame) && $0.intrinsicContentSize.height<=$0.frame.height}
            && box.move!.frame.maxX<box.didIt!.frame.minX && title.text==item.title && title.x+PlannerText.width(title.text,title.font)<box.move!.frame.minX)
        try snapshot(view,folder.appendingPathComponent("mover-\(minutes).png"))
    }
    window.close()
}

/// A title is not cut while its box has a line to spare: the hours go under it. The week's blocks say theirs there too.
private func hourChecks(_ folder:URL,_ checks:Checks)throws{
    let long="Historia de la Moda: telas y patrones"
    let items=[block("largo",long,"Universidad",9,11),block("bajo",long,"Universidad",12,12.5),block("corto","Danza","Universidad",15,17),event("tutor","Tutoría de "+long,18,20)]
    var state=day(8,items);state.mode = .threeDays
    let (view,window)=planner(state,width:960),grid=view.grid
    func texts(_ id:String)->[String]{grid.itemViews[id]!.lines.map(\.text)}
    try checks.check("three days: a long title is whole and its hours go under it: \(texts("largo"))",texts("largo").dropLast().joined(separator:" ")==long && texts("largo").last=="9:00 – 11:00 · Universidad" && grid.itemViews["largo"]!.trailingShown==nil)
    try checks.check("a short title too: one kind of thing in one place: \(texts("corto"))",texts("corto")==["Danza","15:00 – 17:00 · Universidad"] && grid.itemViews["corto"]!.trailingShown==nil)
    try checks.check("half an hour has one line, and its long title goes before the hours: \(texts("bajo"))",texts("bajo").count==1 && texts("bajo")[0].hasPrefix("Historia de la Moda"))
    try checks.check("an event says its hours under its title too: \(texts("tutor"))",texts("tutor").last=="18:00 – 20:00")
    state.now=at(23);view.update(state)
    let claimed=grid.itemViews["largo"]!
    try checks.check("«Lo hice» keeps clear of the title: \(claimed.didIt?.frame ?? .zero)",claimed.didIt?.isHidden==false && claimed.lines.filter{$0.role == .title}.allSatisfy{$0.x+PlannerText.width($0.text,$0.font)+12<=claimed.didIt!.frame.minX})
    state.now=at(8);view.update(state)
    try snapshot(view,folder.appendingPathComponent("tres-dias-horas.png"))
    state.mode = .week;state.items=[block("w","Danza","Universidad",9,11),block("lleno",long,"Universidad",12,13),worked(block("hecho","Correos","Tienda",15,17))];view.update(state)
    try checks.check("week: under the title, the hours where they fit: \(texts("w")) \(texts("lleno")) \(texts("hecho"))",
        (texts("w")==["Danza","9:00 – 11:00","Universidad"] || texts("w")==["Danza","9:00 – 11:00 · Universidad"]) && !texts("lleno").contains{$0.contains("12:00")} && texts("hecho").first=="Correos" && texts("hecho").joined(separator:" · ")=="Correos · 2 h · Tienda")
    for box in ["w","lleno","hecho"].map({grid.itemViews[$0]!}){try checks.check("week: every line inside its box",box.lines.allSatisfy{$0.top>=0 && $0.top+$0.height<=box.bounds.height})}
    state.items=[block("w","Danza","Universidad",10,12)];view.update(state)
    try checks.check("week: the widest hours fit in the smallest window: \(texts("w"))",texts("w").count==3 && texts("w")[1]=="10:00 – 12:00")
    try checks.check("week: the hours are the block's now, not the ones it had: \(texts("w"))",texts("w").contains{$0.contains("10:00") && $0.contains("12:00")})
    state.items=[worked(block("w","Danza","Universidad",10,12))];view.update(state)
    try checks.check("…nor once it is worked: \(texts("w"))",texts("w").dropFirst().first?.hasPrefix("2 h")==true)
    state.items=[block("w","Danza","Universidad",10,12)];view.update(state)
    grid.itemViews["w"]!.changing=true
    try checks.check("week: and while it is dragged: \(texts("w"))",texts("w").last?.hasSuffix("…")==false);grid.itemViews["w"]!.changing=false
    try snapshot(view,folder.appendingPathComponent("semana-horas.png"));window.close()
}

/// A short block begun up to five minutes late (three in a very tall window) and finished at any other: its colour never crosses its title, and its
/// edges stay by where the work was. Also in the week's columns, with their own line.
private func finishedChecks(_ folder:URL,_ checks:Checks)throws{
    for (mode,height) in [(PlannerMode.day,760),(.day,820),(.day,1000),(.week,820)] as [(PlannerMode,CGFloat)]{
        var state=day(20,[]);state.mode=mode
        let (view,window)=planner(state,height:height),grid=view.grid
        for minutes in [20,25,30,35,40,45]{
            var cut:[String]=[],off:[String]=[]
            for late in 0...(height>900 ? 3:5){for end in (late+1)..<minutes{
                var item=block("fin","Preparar la demo","Tienda",10,10+Double(minutes)/60)
                item.finished=true;item.session=span(10+Double(late)/60,10+Double(end)/60);item.realMinutes=end-late
                state.items=[item];view.update(state)
                let box=grid.itemViews["fin"]!,line=box.lines[0],drawn=box.worked[0],real=box.placement.fills[0].offsetBy(dx:0,dy:-box.placement.frame.minY)
                guard box.placement.short,box.bounds.height>PlannerGeometry.minimumHeight+0.5 else{continue}
                if !box.edges.allSatisfy({line.top+line.height<=$0.lowerBound+0.6 || line.top>=$0.upperBound-0.6}){cut.append("\(late)–\(end)")}
                if abs(drawn.minY-max(0,real.minY))+abs(drawn.maxY-min(real.maxY,box.bounds.height))>(mode == .week ? 6.01:7.51){off.append("\(late)–\(end)")}
                if height==820,mode == .day,minutes==30,late==3,end==14{try snapshot(view,folder.appendingPathComponent("terminado-pronto.png"))}
            }}
            try checks.check("\(minutes) min finished early, \(mode) \(Int(height)) pt: the colour cuts its title at \(cut) and is off at \(off)",cut.isEmpty && off.isEmpty)
        }
        window.close()
    }
}

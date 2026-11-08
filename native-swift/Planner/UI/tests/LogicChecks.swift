import AppKit
@testable import PlannerUI

func logicChecks(_ checks:Checks)throws{
    let d=PlannerText.duration
    try checks.check("durations read as the design writes them",[d(0),d(15),d(60),d(100),d(90),d(84),d(65)]==["0","15 min","1 h","1 h 40","1 h 30","1 h 24","1 h 05"])
    func figure(_ item:PlannerItem)->String?{PlannerText.figure(item,now:now)}
    try checks.check("block with session and iPhone",figure(sem)=="1 h 40 de 2 h · iPhone 15 min")
    try checks.check("iPhone in a block without session",figure(paper)=="0 de 1 h 30 · iPhone 1 h 24")
    try checks.check("overrun keeps its figure",figure(mail)=="1 h de 45 min · iPhone 10 min")
    try checks.check("unplanned session label",PlannerText.full(PlannerText.label(call,now:now))=="Sin planificar · Llamada con Budgy · 25 min")
    try checks.check("future block shows its plan",figure(design)=="1 h 30")
    var missed=design;missed.start=at(6);missed.end=at(7)
    try checks.check("past block without session reads zero",figure(missed)=="0 de 1 h")
    try checks.check("proposal named with text",PlannerText.full(PlannerText.label(proposal,now:now))=="Propuesta · Preparar entrega SEM · 1 h 30")
    try checks.check("events carry no figure",figure(tutor)==nil && PlannerText.label(tutor,now:now).secondary=="Universidad")
    let voice=PlannerText.accessibility(sem,now:now,calendar:utc)
    try checks.check("VoiceOver has kind, full title, hours and figure",voice=="Bloque profundo, «Estudiar SEM · ejercicios del tema 4», 9:00 a 11:00, 1 h 40 de 2 h · iPhone 15 min, Todoist · Universidad")
    try checks.check("routine VoiceOver says done",PlannerText.accessibility(gym,now:now,calendar:utc).hasPrefix("Rutina hecha, «Gimnasio»"))

    // Text fitting: the title gives way, the figure stays whole.
    let label=PlannerText.label(sem,now:now)
    let inline=PlannerText.lines(label,width:260,height:24)
    try checks.check("short block fits inline with the whole figure",inline.inline && inline.figure==["1 h 40 de 2 h · iPhone 15 min"] && inline.title.hasSuffix("…") && inline.title.hasPrefix("Estudiar"))
    try checks.check("inline line fits its width",PlannerText.width(inline.title,PlannerText.titleFont)+PlannerText.width(" · "+inline.figure[0],PlannerText.figureFont)<=260)
    let narrow=PlannerText.lines(label,width:120,height:24)
    try checks.check("too narrow inline drops the title before the figure",narrow.title.isEmpty && narrow.figure==["1 h 40 de 2 h · iPhone 15 min"])
    let stacked=PlannerText.lines(label,width:72,height:96)
    try checks.check("stacked figure wraps by parts and is never cut",!stacked.inline && stacked.figure==["1 h 40 de 2 h","iPhone","15 min"] && stacked.figure.allSatisfy{PlannerText.width($0,PlannerText.figureFont)<=72})
    try checks.check("stacked title shortened",stacked.title.hasSuffix("…"))
    let tall=PlannerText.lines(PlannerText.label(mail,now:now),width:76,height:36)
    try checks.check("without rows for both, the title gives way to the whole figure",!tall.inline && tall.title.isEmpty && tall.figure==["1 h de 45 min","iPhone 10 min"])
    let narrowProposal=PlannerText.lines(PlannerText.label(proposal,now:now),width:70,height:72)
    try checks.check("narrow proposal keeps «Propuesta» and its title on two lines",narrowProposal.lead=="Propuesta" && narrowProposal.title.hasPrefix("Prepar") && narrowProposal.figure==["1 h 30"])
    let routine=PlannerText.lines(PlannerText.label(gym,now:now),width:200,height:24)
    let tight=PlannerText.lines(PlannerText.label(gym,now:now),width:60,height:24)
    try checks.check("routine streak follows a whole title only",routine.title=="Gimnasio" && routine.secondary=="racha 5" && tight.title=="Gimnasio" && tight.secondary==nil)
    let session=PlannerText.lines(PlannerText.label(call,now:now),width:150,height:24)
    try checks.check("unplanned lead and minutes stay whole",session.inline && session.title.hasPrefix("Sin planificar · ") && session.figure==["25 min"])

    // Overlaps and columns.
    let lanes=PlannerGeometry.lanes([("a",at(9),at(11)),("b",at(9.5),at(10)),("c",at(11),at(12)),("d",at(13),at(14))])
    try checks.check("overlapping items share a cluster",lanes["a"]!.count==2 && lanes["b"]!.count==2 && lanes["a"]!.lane != lanes["b"]!.lane)
    try checks.check("touching items keep full width",lanes["c"]!.count==1 && lanes["d"]!.count==1)
    let reused=PlannerGeometry.lanes([("a",at(9),at(10)),("b",at(9.5),at(11)),("c",at(10),at(10.5))])
    try checks.check("a freed column is reused",reused["c"]!.lane==0 && reused["c"]!.count==2)
    let geometry=PlannerGeometry(state:state(.day),width:648)
    let placed=Dictionary(uniqueKeysWithValues:geometry.placements(state(.day).items,mode:.day).map{($0.item.id,$0)})
    try checks.check("day shows only its own day",Set(placed.keys)==Set(monday.map(\.id)))
    try checks.check("block and the event inside it sit side by side",placed["sem"]!.lanes==2 && placed["meeting"]!.lanes==2 && !placed["sem"]!.frame.intersects(placed["meeting"]!.frame))
    try checks.check("short routine keeps 24 px and its own column",placed["gym"]!.frame.height>=24 && placed["gym"]!.outline.height>=24 && placed["gym"]!.lanes==2 && !placed["gym"]!.frame.intersects(placed["paper"]!.frame))
    let m=placed["mail"]!
    try checks.check("overrun fill leaves the outline",m.fill!.maxY>m.outline.maxY+15 && abs(m.frame.height-(12+25/60.0-11.25)*48)<0.5)
    try checks.check("iPhone after the overrun hatches outside the outline",m.hatches.count==1 && m.hatches[0].minY>=m.outline.maxY)
    try checks.check("iPhone without session hatches with no fill",placed["paper"]!.fill==nil && placed["paper"]!.hatches.count==1)
    try checks.check("unplanned session is a fill without outline",placed["call"]!.fill==placed["call"]!.outline)
    let week=PlannerGeometry(state:state(.week),width:900).placements(state(.week).items,mode:.week)
    try checks.check("week paints no routines",!week.contains{$0.item.kind == .routine} && week.contains{$0.item.id=="b3"} && Set(week.map(\.day))==Set(0..<7))
    let narrowWeek=Dictionary(uniqueKeysWithValues:PlannerGeometry(state:state(.week),width:660).placements(state(.week).items,mode:.week).filter{$0.day==0}.map{($0.item.id,$0)})
    if let s=narrowWeek["sem"],let m=narrowWeek["meeting"]{
        try checks.check("narrow week cascades: the covered block keeps an uncovered strip for its label",s.cascaded && m.cascaded && m.lane>s.lane &&
            s.uncovered==m.frame.minX-s.frame.minX && (s.uncovered ?? 0)>=s.frame.width/2-1 && m.uncovered==nil)
    }else{try checks.check("narrow week places sem and meeting",false)}
    let three=PlannerGeometry(state:state(.threeDays),width:900)
    try checks.check("three days from the anchor",three.days==[at(0),at(0,day:1),at(0,day:2)])
    var sunday=state(.week);sunday.anchor=at(10,day:6)
    try checks.check("week starts on Monday",PlannerGeometry(state:sunday,width:900).days.first==at(0))
    // DST in Europe/Madrid: the lines are wall-clock hours, so drawing, snapping and drops follow the local clock.
    var madrid=Calendar(identifier:.gregorian);madrid.timeZone=TimeZone(identifier:"Europe/Madrid")!;madrid.firstWeekday=2
    for (name,month,day) in [("DST start 29/03/2026",3,29),("DST end 25/10/2026",10,25)]{
        func local(_ hour:Int)->Date{madrid.date(from:DateComponents(year:2026,month:month,day:day,hour:hour))!}
        let item=PlannerItem(id:"dst",kind:.block,title:"Bloque",start:local(9),end:local(10),depth:.deep,editable:true)
        var dst=state(.day,items:[item]);dst.calendar=madrid;dst.anchor=local(12)
        let g=PlannerGeometry(state:dst,width:648),p=g.placements([item],mode:.day)[0],line=9*PlannerGeometry.hourHeight
        try checks.check(name+": 09:00 sits on the 9:00 line and a drop there returns 09:00",g.days==[local(0)] && g.y(local(9),day:0)==line && g.y(local(4),day:0)==4*PlannerGeometry.hourHeight &&
            p.frame.minY==line && p.frame.height==PlannerGeometry.hourHeight && g.snap(day:0,y:line)==local(9) && g.time(at:NSPoint(x:100,y:line+5))?.date==local(9) &&
            g.snap(day:0,y:line+10,rule:.down)==local(9) && g.snap(day:0,y:g.height)==g.dayEnd(0))
    }
    try checks.check("snapping to 15 minutes",geometry.snap(day:0,y:48*9+20)==at(9.5) && geometry.time(at:NSPoint(x:20,y:100))==nil)
    try checks.check("range titles",PlannerDates.rangeTitle(mode:.day,anchor:at(0),calendar:utc)=="Lunes, 9 de noviembre" &&
        PlannerDates.rangeTitle(mode:.week,anchor:at(0),calendar:utc)=="9 – 15 de noviembre" &&
        PlannerDates.rangeTitle(mode:.week,anchor:at(0,day:21),calendar:utc)=="30 nov – 6 dic")
    try checks.check("risk notice",PlannerRiskBanner.message(PlannerRisk(tasks:["Entrega SEM"]))=="En riesgo: «Entrega SEM» vence hoy y no tiene hueco" &&
        PlannerRiskBanner.message(PlannerRisk(tasks:["A","B"]))=="En riesgo: 2 tareas vencen hoy y no tienen hueco")
    let pasteboard=NSPasteboard(name:NSPasteboard.Name("planner-checks-\(ProcessInfo.processInfo.processIdentifier)"))
    pasteboard.clearContents();pasteboard.writeObjects([PlannerPasteboard.item(taskID:"todoist:9")])
    try checks.check("pasteboard type round trip",PlannerPasteboard.taskID(from:pasteboard)=="todoist:9" && PlannerPasteboard.task.rawValue=="local.angel.deepwork.task-id")
    pasteboard.releaseGlobally()
}

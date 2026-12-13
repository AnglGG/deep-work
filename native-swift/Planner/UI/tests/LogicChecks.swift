import AppKit
@testable import PlannerUI

func logicChecks(_ checks:Checks)throws{
    let d=PlannerText.duration
    try checks.check("durations read as the design writes them",[d(0),d(15),d(60),d(100),d(90),d(84),d(65)]==["0 min","15 min","1 h","1 h 40","1 h 30","1 h 24","1 h 05"])
    func figure(_ item:PlannerItem)->String?{PlannerText.figure(item,now:now)}
    func sub(_ item:PlannerItem)->(text:String,explicit:Bool){PlannerText.sub(item,now:now,calendar:utc)}
    try checks.check("block with session and iPhone: the card leaves the iPhone to its lane",figure(sem)=="1 h 40 de 2 h")
    try checks.check("iPhone alone in a block without session draws no figure on the card",figure(paper)==nil)
    try checks.check("overrun keeps its figure",figure(mail)=="1 h de 45 min")
    try checks.check("unplanned session label",PlannerText.unplanned(call)=="Llamada con Budgy · 25 min" && PlannerText.unplannedSub(call,utc)=="12:40 – 13:05 · 25 min")
    try checks.check("future block shows its origin and plan",figure(design)==nil && sub(design)==("Deep Work · 1 h 30",true))
    var missed=design;missed.start=at(6);missed.end=at(7);missed.done=true
    try checks.check("a done block without session reads zero",figure(missed)=="0 de 60 min")
    var short=design;short.start=at(9);short.end=at(9.5);short.realMinutes=20;short.session=span(9,9+20/60.0)
    try checks.check("under an hour reads «20 de 30 min»",figure(short)=="20 de 30 min")
    var active=sem;active.active=true
    try checks.check("the active block says «En curso»",sub(active).text=="En curso · 1 h 40 de 2 h")
    try checks.check("events read just their hours, without «Google»",figure(tutor)==nil && sub(tutor)==("15:00 – 16:00",true))
    try checks.check("routine streak",sub(gym)==("racha 5",true) && sub(meditate)==("20:00 – 20:10",false))
    var given=design;given.subtitle="Budgy · 2 h"
    try checks.check("an explicit subtitle wins",sub(given)==("Budgy · 2 h",true))
    let voice=PlannerText.accessibility(sem,now:now,calendar:utc)
    try checks.check("VoiceOver has kind, full title, hours and figure",voice=="Bloque profundo, «Estudiar SEM · ejercicios del tema 4», 9:00 a 11:00, 1 h 40 de 2 h, Todoist · Universidad")
    try checks.check("routine VoiceOver says done",PlannerText.accessibility(gym,now:now,calendar:utc).hasPrefix("Rutina hecha, «Gimnasio»"))
    // Text fitting as CSS: titles wrap by words (long words break), short rows end with «…».
    let lines=PlannerText.wrap("Sincronización de cuentas",width:90,font:PlannerText.titleFont)
    try checks.check("titles wrap by words",lines.count==2 && lines.allSatisfy{PlannerText.width($0,PlannerText.titleFont)<=90} && lines.joined(separator:" ")=="Sincronización de cuentas")
    let font=PlannerText.titleFont,fits={(lines:[String],width:CGFloat) in lines.allSatisfy{PlannerText.width($0,font)<=width}}
    let words=Set("Vulnerabilidades de seguridad web".split(separator:" ").map(String.init))
    let long=PlannerText.wrap("Vulnerabilidades",width:60,font:font)
    try checks.check("a word longer than the line is cut with «…», never split \(long)",long.count==1 && long[0].hasSuffix("…") && long[0].hasPrefix("Vul") && fits(long,60))
    let several=PlannerText.wrap("Vulnerabilidades de seguridad web",width:80,font:font)
    try checks.check("several lines keep whole words \(several)",several.count>1 && fits(several,80) && several[0].hasSuffix("…") &&
        several.dropFirst().allSatisfy{$0.split(separator:" ").allSatisfy{words.contains(String($0))}})
    let one=PlannerText.wrap("Vulnerabilidades de seguridad web",width:200,font:font,maxLines:1)
    try checks.check("one line ends with «…» after a whole word \(one)",one.count==1 && fits(one,200) && one[0].hasSuffix("…") &&
        one[0].dropLast().split(separator:" ").allSatisfy{words.contains(String($0))})
    let two=PlannerText.wrap("Repaso de vulnerabilidades de seguridad web",width:120,font:font,maxLines:2)
    try checks.check("the last visible line ends with «…» \(two)",two.count==2 && fits(two,120) && two[1].hasSuffix("…") && !two[0].hasSuffix("…"))
    try checks.check("text that fits is untouched",PlannerText.wrap("Correos",width:200,font:font,maxLines:1)==["Correos"])
    let notes=PlannerText.wrap("https://example.com/muy/larga/ruta",width:60,font:font,breaksLongWords:true)
    try checks.check("the card's notes still break a long link",notes.count>1 && fits(notes,60) && notes.joined()=="https://example.com/muy/larga/ruta")
    let cut=PlannerText.ellipsized(sem.title,width:120,font:PlannerText.titleFont)
    try checks.check("short rows cut with «…»",cut.hasSuffix("…") && cut.hasPrefix("Estudiar") && PlannerText.width(cut,PlannerText.titleFont)<=120 && PlannerText.ellipsized("Correos",width:200,font:PlannerText.titleFont)=="Correos")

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
    try checks.check("short routine keeps 26 px and its own column",placed["gym"]!.frame.height>=26 && placed["gym"]!.lanes==2 && !placed["gym"]!.frame.intersects(placed["paper"]!.frame))
    let m=placed["mail"]!,h=PlannerGeometry.hourHeight
    try checks.check("boxes sit 1 px under their line, 2 px shorter",m.frame.minY==geometry.y(at(11.25),day:0)+1 && m.frame.height==0.75*h-2)
    try checks.check("overrun fill leaves the outline",m.fills.count==2 && m.fills[1].maxY>m.frame.maxY+15 && abs(m.fills[0].height-((12+5/60.0-11.25)*h-1))<0.5)
    let s=placed["sem"]!
    let phone=geometry.fill(sem.iPhone[0].start,sem.iPhone[0].end,day:0,x:s.frame.minX,width:s.frame.width)!
    try checks.check("the iPhone time is left out of the fill, with nothing drawn over the box",s.fills.count==2 && s.fills.allSatisfy{!$0.intersects(phone.insetBy(dx:0,dy:1))}
        && s.reach==(s.fills+s.distractions).reduce(s.frame){$0.union($1)}.insetBy(dx:-12,dy:-12))
    try checks.check("iPhone without session draws nothing on the box",placed["paper"]!.fills.isEmpty)
    try checks.check("a done routine is filled",placed["gym"]!.fills.count==1 && placed["meditate"]!.fills.isEmpty)
    // Today's column keeps the activity strip's lane (reserved before any use arrives); the rest is the session's.
    let lane=geometry.activityWidth(0)>0 ? geometry.activityWidth(0)+PlannerGeometry.activityGap : 0
    try checks.check("unplanned session is a fill without outline, full column beside the strip's lane",placed["call"]!.fills.isEmpty && placed["call"]!.frame.minX==geometry.columnX(0)+5+lane && placed["call"]!.frame.width==geometry.columnWidth-5-lane-(geometry.columnWidth>=400 ? 16 : 4))
    let standup=PlannerItem(id:"standup",kind:.event,title:"Daily",start:at(12.75),end:at(13),account:"CutMax")
    let crowded=Dictionary(uniqueKeysWithValues:geometry.placements([call,standup],mode:.day).map{($0.item.id,$0)})
    try checks.check("an event during unplanned work sits beside it, not over its text",crowded["call"]!.lanes==2 && crowded["standup"]!.lanes==2
        && !crowded["call"]!.frame.intersects(crowded["standup"]!.frame))
    let red=PlannerGrid.union([DateInterval(start:at(9),end:at(9.2)),DateInterval(start:at(9.1),end:at(9.3)),DateInterval(start:at(9.4),end:at(9.5)),DateInterval(start:at(10),end:at(10))])
    try checks.check("the strip's red edge is the exact union of its spans: overlaps once, gaps kept, empty dropped",
        red==[DateInterval(start:at(9),end:at(9.3)),DateInterval(start:at(9.4),end:at(9.5))])
    try checks.check("the day runs 00:00 to 24:00 whatever it holds",geometry.firstHour==0 && geometry.lastHour==24 && geometry.height==12+24*h+14)
    var early=state(.day);early.now=at(3)
    var past=state(.day);past.anchor=at(0,day:-1)
    var later=state(.day,items:weekItems().filter{$0.kind != .routine});later.anchor=at(0,day:1)
    try checks.check("today opens four hours before now, never before 0:00",PlannerGeometry.openingHour(state(.day))==9 &&
        PlannerGeometry.openingHour({var s=state(.day);s.now=at(12+40/60.0);return s}())==8 && PlannerGeometry.openingHour(early)==0)
    try checks.check("another day opens at its first block, or 8:00",PlannerGeometry.openingHour(later)==9 && PlannerGeometry.openingHour(past)==8)
    let late=PlannerItem(id:"late",kind:.block,title:"Repaso",start:at(19),end:at(20),depth:.deep,editable:true,
        session:span(19,21.5),realMinutes:150,taskID:"todoist:9",source:"Todoist",project:"Universidad")
    try checks.check("real work late in the day keeps the 24 h range",PlannerGeometry(state:state(.day,items:[late]),width:900).lastHour==24)
    let night=PlannerGeometry(state:state(.day,items:[]),width:900)
    try checks.check("a block can start at 2:00 or 23:00",night.snap(day:0,y:night.y(hour:2))==at(2) && night.snap(day:0,y:night.y(hour:23))==at(23) &&
        night.y(at(23+59/60.0),day:0)<night.height-14)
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
        let g=PlannerGeometry(state:dst,width:648),p=g.placements([item],mode:.day)[0],line=g.y(hour:9)
        try checks.check(name+": 09:00 sits on the 9:00 line and a drop there returns 09:00",g.days==[local(0)] && g.y(local(9),day:0)==line && g.y(local(12),day:0)==g.y(hour:12) &&
            p.frame.minY==line+1 && p.frame.height==PlannerGeometry.hourHeight-2 && g.snap(day:0,y:line)==local(9) && g.time(at:NSPoint(x:100,y:line+5))?.date==local(9) &&
            g.snap(day:0,y:line+10,rule:.down)==local(9) && g.snap(day:0,y:g.height)==local(g.lastHour))
    }
    try checks.check("snapping to 15 minutes",geometry.snap(day:0,y:geometry.y(hour:9.5)+5)==at(9.5) && geometry.time(at:NSPoint(x:20,y:100))==nil)
    try checks.check("range titles",PlannerDates.rangeTitle(mode:.day,anchor:at(0),calendar:utc)=="Lunes, 9 de noviembre" &&
        PlannerDates.rangeTitle(mode:.threeDays,anchor:at(0),calendar:utc)=="9 – 11 de noviembre" &&
        PlannerDates.rangeTitle(mode:.threeDays,anchor:at(0,day:21),calendar:utc)=="30 nov – 2 dic" &&
        PlannerDates.rangeTitle(mode:.threeDays,anchor:at(0,day:52),calendar:utc)=="31 dic 2026 – 2 ene 2027" &&
        PlannerDates.rangeTitle(mode:.week,anchor:at(0),calendar:utc)=="9 – 15 de noviembre" &&
        PlannerDates.rangeTitle(mode:.week,anchor:at(0,day:21),calendar:utc)=="30 nov – 6 dic")
    let dayTitles=PlannerDates.rangeTitles(mode:.day,anchor:at(0),calendar:utc),weekTitles=PlannerDates.rangeTitles(mode:.week,anchor:at(0),calendar:utc)
    try checks.check("shorter range titles \(dayTitles) \(weekTitles)",dayTitles==["Lunes, 9 de noviembre","9 de noviembre","lun 9 nov"] &&
        weekTitles==["9 – 15 de noviembre","9 – 15 nov"] && PlannerDates.rangeTitles(mode:.week,anchor:at(0,day:21),calendar:utc)==["30 nov – 6 dic"])
    let barFont=NSFont.systemFont(ofSize:13,weight:.semibold)
    try checks.check("the bar takes the first title that fits",PlannerDates.fitting(dayTitles,width:400,font:barFont)=="Lunes, 9 de noviembre" &&
        PlannerDates.fitting(dayTitles,width:PlannerText.width("9 de noviembre",barFont),font:barFont)=="9 de noviembre" &&
        PlannerDates.fitting(dayTitles,width:PlannerText.width("lun 9 nov",barFont),font:barFont)=="lun 9 nov" &&
        PlannerDates.fitting(dayTitles,width:30,font:barFont).hasSuffix("…"))
    var titles=state(.day);titles.anchor=at(0,day:1)
    try checks.check("day titles",PlannerDates.dayTitle(at(0),state:state(.threeDays))=="Hoy · lun 9" && PlannerDates.dayTitle(at(0,day:1),state:state(.threeDays))=="mar 10" &&
        PlannerDates.dayTitle(at(0,day:1),state:titles)=="Mañana · mar 10" && { var s=state(.day);s.shortDayTitles=true;return PlannerDates.dayTitle(at(0),state:s)=="Hoy" }())
    try checks.check("risk notice",PlannerRiskBanner.message(PlannerRisk(tasks:["Entrega SEM"]))=="En riesgo: «Entrega SEM» vence hoy y no tiene hueco" &&
        PlannerRiskBanner.message(PlannerRisk(tasks:["A","B"]))=="En riesgo: 2 tareas vencen hoy y no tienen hueco")
    let pasteboard=NSPasteboard(name:NSPasteboard.Name("planner-checks-\(ProcessInfo.processInfo.processIdentifier)"))
    pasteboard.clearContents();pasteboard.writeObjects([PlannerPasteboard.item(taskID:"todoist:9")])
    try checks.check("pasteboard type round trip",PlannerPasteboard.taskID(from:pasteboard)=="todoist:9" && PlannerPasteboard.task.rawValue=="local.angel.deepwork.task-id")
    pasteboard.releaseGlobally()
}

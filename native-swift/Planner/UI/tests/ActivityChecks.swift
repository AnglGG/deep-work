import AppKit
@testable import PlannerUI

/// The day view's activity strip: what was really used, app by app, beside the planned blocks.
func activityChecks(_ root:URL,_ checks:Checks)throws{
    let used=[PlannerActivity(start:at(8.5),end:at(9.75),apps:[PlannerApp(name:"T3 Code",minutes:55),PlannerApp(name:"TikTok",minutes:14,iPhone:true,distraction:true),PlannerApp(name:"Zen",minutes:6)]),
              PlannerActivity(start:at(9.9),end:at(10.4),apps:[PlannerApp(name:"Zen",minutes:30)]),
              PlannerActivity(start:at(10.5),end:at(11.5),apps:[PlannerApp(name:"Xcode",minutes:50),PlannerApp(name:"WhatsApp",minutes:10,distraction:true)]),
              PlannerActivity(start:at(12),end:at(12.3),apps:[PlannerApp(name:"TikTok",minutes:16,iPhone:true,distraction:true)],iPhone:true)]
    var day=state(.day,items:[sem,mail]);day.activity=used
    let plain=PlannerGeometry(state:state(.day,items:[sem,mail]),width:900)
    let strip=PlannerGeometry(state:day,width:900)
    let before=plain.placements([sem,mail],mode:.day).first{$0.item.id=="sem"}!.frame
    let after=strip.placements([sem,mail],mode:.day).first{$0.item.id=="sem"}!.frame
    // P1: the lane is reserved before any use arrives, so nothing moves when it does.
    try checks.check("The strip takes 112 pt plus 8 on the left of a wide day, reserved with or without activity: the blocks never move",
        strip.activityWidth==112 && plain.activityWidth(0)==112 && before==after
        && plain.placements([sem,mail],mode:.day).map(\.frame)==strip.placements([sem,mail],mode:.day).map(\.frame))
    for (mode,width) in [(PlannerMode.day,CGFloat(1000)),(.threeDays,1000),(.day,560),(.threeDays,1440)]{
        var with=state(mode,items:[sem,mail]);with.activity=used
        let a=PlannerView(state:state(mode,items:[sem,mail]));a.frame=NSRect(x:0,y:0,width:width,height:700)
        let b=PlannerView(state:with);b.frame=a.frame
        let wa=host(a),wb=host(b)
        let frames={(v:PlannerView) in v.grid.itemViews.mapValues(\.frame)}
        try checks.check("\(mode) \(Int(width)): event frames are identical with and without activity data",frames(a)==frames(b) && !frames(a).isEmpty)
        wa.close();wb.close()
    }
    let rects=strip.activityRects(used)
    try checks.check("Each stretch sits in its lane at its hours, left of the blocks: Mac 84 pt, 4 apart, iPhone 24 pt",rects.count==4
        && rects.allSatisfy{$0.rect.minX==strip.laneX(0,iPhone:$0.activity.iPhone) && $0.rect.maxX<=after.minX-8+0.5}
        && rects.filter{!$0.activity.iPhone}.allSatisfy{$0.rect.minX==strip.activityX(0) && $0.rect.width==84}
        && rects.filter(\.activity.iPhone).allSatisfy{$0.rect.minX==strip.activityX(0)+88 && $0.rect.width==24}
        && abs(rects[0].rect.minY-(strip.y(at(8.5),day:0)+1))<0.5)
    var slim=state(.threeDays);slim.activity=used
    try checks.check("The slim strip keeps the iPhone's 24 pt and gives the Mac 44",
        { let g=PlannerGeometry(state:slim,width:1000);return g.macLaneWidth==44 && g.laneX(0,iPhone:true)==g.activityX(0)+48 }())
    let glance=PlannerActivity(start:at(9),end:at(9)+40,apps:[PlannerApp(name:"WhatsApp",minutes:1,iPhone:true)],iPhone:true)
    try checks.check("An iPhone glance is a 10 pt bead centred on its moment, never a Mac stretch's 18",
        strip.activityRects([glance]).first.map{$0.rect.height==10 && abs($0.rect.midY-strip.y(at(9)+20,day:0))<1.5}==true)
    try checks.check("A slimmer strip in 3 days; none in columns under 240 pt (week, 3 days in a small window) or without activity",
        { var three=state(.threeDays);three.activity=used;return PlannerGeometry(state:three,width:1000).activityWidth==72
            && PlannerGeometry(state:three,width:700).activityWidth==0 }()
        && { var week=state(.week);week.activity=used;return PlannerGeometry(state:week,width:1400).activityWidth==0 }()
        && PlannerGeometry(state:day,width:380).activityWidth==72 && PlannerGeometry(state:day,width:200).activityWidth==0)
    // A coming day has nothing to show: no lane in its column.
    var coming=state(.threeDays);coming.anchor=utc.date(byAdding:.day,value:1,to:coming.anchor)!
    let ahead=PlannerGeometry(state:coming,width:1440)
    try checks.check("A coming day reserves no strip; today and past days do",(0..<3).allSatisfy{ahead.activityWidth($0)==0}
        && { let g=PlannerGeometry(state:state(.threeDays),width:1440);return (0..<3).map{g.activityWidth($0)}.filter{$0>0}.count>=1 }())
    // 3 days in a wide window: each column has its strip, and each stretch sits in its own day's column.
    var wideThree=state(.threeDays);wideThree.activity=used
    let three=PlannerGeometry(state:wideThree,width:1900),threeRects=three.activityRects(used)
    try checks.check("3 days in a wide window shows the strip in its day's column",three.activityWidth==112 && threeRects.count==4
        && threeRects.allSatisfy{r in (0..<3).contains{three.dayIndex(r.activity.start)==$0 && r.rect.minX==three.laneX($0,iPhone:r.activity.iPhone)}})
    try checks.check("The help tag says the stretch's hours and minutes, then each app with its minutes, distraction and device",
        PlannerText.activity(used[0],utc)=="8:30 – 9:45 · 1 h 15\nT3 Code 55 min · TikTok 14 min (distracción) · iPhone · Zen 6 min"
        && PlannerText.activity(used[1],utc)=="9:54 – 10:24 · 30 min\nZen 30 min")
    try checks.check("An iPhone stretch's help tag names the device and counts only the minutes used",
        PlannerText.activity(used[3],utc)=="iPhone · 12:00 – 12:18 · 16 min\nTikTok 16 min (distracción)")
    for dark in [false,true]{
        let view=PlannerView(state:day);view.frame=NSRect(x:0,y:0,width:960,height:700)
        let window=host(view,dark:dark);view.scroll(toHour:8)
        let point=NSPoint(x:rects[0].rect.midX,y:rects[0].rect.midY)
        try checks.check("Hovering a stretch shows its help tag (\(dark ? "dark":"light"))",
            view.grid.view(view.grid,stringForToolTip:0,point:point,userData:nil).hasPrefix("8:30 – 9:45"))
        try snapshot(view,root.appendingPathComponent("activity-\(dark ? "dark":"light")-day.png"))
        window.close()
    }
    // Ángel's real 10/11 (stretches of use as the organizer builds them), in his usual window (~1000 pt):
    // 3 days with the slim strip, and the day view with the full one.
    func app(_ name:String,_ minutes:Int,_ distraction:Bool=false)->PlannerApp{PlannerApp(name:name,minutes:minutes,distraction:distraction)}
    // Ángel's real 10/11 with the iPhone (TikTok) inside the Mac's work, as the organizer builds them.
    func span(_ from:Double,_ to:Double)->DateInterval{DateInterval(start:at(from),end:at(to))}
    // Two lanes, as the organizer builds them: the Mac keeps its time where the iPhone overlapped it.
    func phone(_ from:Double,_ to:Double,_ name:String,_ distraction:Bool=true)->PlannerActivity{
        PlannerActivity(start:at(from),end:at(to),apps:[PlannerApp(name:name,minutes:Int(((to-from)*60).rounded()),iPhone:true,distraction:distraction,spans:[span(from,to)])],
            distraction:distraction ? [span(from,to)]:[],iPhone:true)}
    let real=[PlannerActivity(start:at(8.6),end:at(10.7),apps:[app("Zen",77),app("T3 Code",30)]),
              PlannerActivity(start:at(12.8),end:at(15.1),apps:[app("T3 Code",125),app("WhatsApp",8,true),app("Zen",4)],distraction:[span(13.7,13.75),span(14.77,14.9)]),
              PlannerActivity(start:at(15.3),end:at(16.4),apps:[app("T3 Code",58),app("WhatsApp",8,true)],distraction:[span(15.97,16.1)]),
              PlannerActivity(start:at(17.2),end:at(17.7),apps:[app("Visual Studio Code Insiders",24)]),
              PlannerActivity(start:at(18.5),end:at(18+40/60),apps:[app("T3 Code",10)]),
              phone(9.55,9.7,"TikTok"),phone(10.02,10.67,"TikTok"),phone(12,12.23,"TikTok"),phone(12.83,13,"TikTok"),
              phone(14.03,14.22,"TikTok"),phone(15.5,15.55,"Instagram"),phone(16.9,17.0,"Notas",false)]
    // A deep block over the afternoon: only the distraction inside it turns red; the morning's TikTok stays grey.
    var focus=PlannerItem(id:"focus",kind:.block,title:"Informe de prácticas",start:at(12.75),end:at(15.25),depth:.deep,editable:true,
        session:span(12.75,15.1),realMinutes:120)
    focus.distraction=[span(12.83,13),span(13.7,13.75),span(14.03,14.22),span(14.77,14.9)]
    try checks.check("A 10-minute stretch is drawn tall enough for its name",
        { var shown=state(.day);shown.activity=real;return PlannerGeometry(state:shown,width:1000).activityRects(real).filter{!$0.activity.iPhone}.allSatisfy{$0.rect.height>=18} }())
    for mode in [PlannerMode.threeDays,.day]{
        var shown=state(mode,items:[focus]);shown.activity=real
        let view=PlannerView(state:shown);view.frame=NSRect(x:0,y:0,width:1000,height:900)
        let window=host(view,dark:true);view.scroll(toHour:9)
        try snapshot(view,root.appendingPathComponent("activity-dark-real-\(mode == .day ? "day":"three-days").png"))
        window.close()
    }
}

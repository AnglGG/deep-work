import AppKit
@testable import PlannerUI

/// Option B «Avisos»: the usage strip is a choice, focus distraction is told on its block (red line, or a pill in a
/// one-line box) with its uses in the block's card, and the day's use opens from «iPhone · total ▾» in its header.
func usageChecks(_ root:URL,_ checks:Checks)throws{
    func use(_ name:String,_ hour:Double,_ seconds:Double,day:Int=0,iPhone:Bool=true)->PlannerUse{
        PlannerUse(name:name,start:at(hour,day:day),end:at(hour,day:day).addingTimeInterval(seconds),iPhone:iPhone)}
    func phone(_ from:Double,_ to:Double,_ name:String,day:Int=0,distraction:Bool=true)->PlannerActivity{
        PlannerActivity(start:at(from,day:day),end:at(to,day:day),apps:[PlannerApp(name:name,minutes:Int(((to-from)*60).rounded()),iPhone:true,
            distraction:distraction,spans:[span(from,to,day:day)])],iPhone:true)}

    var off=state(.threeDays);off.showsUsageStrip=false
    var dayOff=state(.day);dayOff.showsUsageStrip=false
    try checks.check("The usage strip is off unless chosen: no lane in Día or 3 días, and blocks keep the whole column",
        PlannerGeometry(state:off,width:1000).activityWidth==0 && PlannerGeometry(state:dayOff,width:1000).activityWidth==0
        && PlannerGeometry(state:state(.day),width:1000).activityWidth>0)

    try checks.check("A use's length reads in seconds, minutes and hours",
        PlannerText.seconds(31)=="31 s" && PlannerText.seconds(92)=="1 min 32 s" && PlannerText.seconds(120)=="2 min" && PlannerText.seconds(3900)=="1 h 05")

    var budky=PlannerItem(id:"budky",kind:.block,title:"Budky",start:at(17.25,day:-1),end:at(18.5,day:-1),depth:.deep,editable:true,
        session:span(17.25,18.5,day:-1),realMinutes:70)
    budky.distractionUses=[use("Instagram",17.7,84,day:-1),use("TikTok",18.03,102,day:-1),use("TikTok",18.45,31,day:-1)]
    budky.distraction=budky.distractionUses.map{DateInterval(start:$0.start,end:$0.end)}
    var shallow=budky;shallow.depth = .shallow
    var rows=budky;rows.parts=[PlannerBlockPart(id:"t",title:"Tarea",minutes:30)]
    try checks.check("A deep block tells its focus distraction with a chevron; shallow blocks and task rows do not",
        PlannerText.focus(budky)=="3 distracciones en foco · 3 min 37 s ›" && PlannerText.focus(shallow)==nil && PlannerText.focus(rows)==nil)

    // Three days up to tonight: two of them used, the block above, and a one-line block with one distraction.
    var short=PlannerItem(id:"short",kind:.block,title:"Vuln · test P3",start:at(20.25,day:-2),end:at(20.6,day:-2),depth:.deep,editable:true,
        session:span(20.25,20.6,day:-2),realMinutes:20)
    short.distractionUses=[use("YouTube",20.4,103,day:-2,iPhone:false)];short.distraction=[span(20.4,20.43,day:-2)]
    let exam=PlannerItem(id:"exam",kind:.block,title:"Examen Vulnerabilidades",start:at(13,day:-1),end:at(13.75,day:-1),depth:.deep,editable:true,
        session:span(13,13.75,day:-1),realMinutes:45)
    var tight=exam;tight.distractionUses=[use("Instagram",13.4,122,day:-1)];tight.distraction=[span(13.4,13.44,day:-1)]
    var shown=PlannerState(mode:.threeDays,anchor:at(0,day:-2),now:at(21.6),items:[budky,short,tight],calendar:utc)
    shown.activity=[phone(9.2,9.6,"WhatsApp",day:-2,distraction:false),phone(20.4,20.43,"Instagram",day:-2),
                    phone(13.4,13.44,"Instagram",day:-1),phone(17.7,17.73,"Instagram",day:-1),phone(18.03,18.07,"TikTok",day:-1),
                    phone(21,21.3,"Safari",day:-1,distraction:false),
                    PlannerActivity(start:at(16,day:-1),end:at(18.5,day:-1),apps:[PlannerApp(name:"Xcode",minutes:120),PlannerApp(name:"Zen",minutes:20)])]
    let usage=PlannerUsageDay.make(shown,day:at(0,day:-1))
    try checks.check("The day's use sums the iPhone, counts its uses and lists the focus distraction in order",
        usage?.minutes==25 && usage?.uses==4 && usage?.focus.map(\.app)==["Instagram","Instagram","TikTok","TikTok"]
        && usage?.focus.first?.block=="Examen Vulnerabilidades" && (usage?.hours[21] ?? 0)==18 && usage?.apps.first?.name=="Safari"
        && usage?.mac?.top=="Xcode" && usage?.button=="iPhone · 25 min ▾")
    try checks.check("A coming day or one with nothing used has no «iPhone · total ▾»",
        PlannerUsageDay.make(shown,day:at(0,day:1))==nil)

    // A use across midnight counts in each day only its own seconds, from a block with task rows too.
    var night=PlannerItem(id:"night",kind:.block,title:"Noche",start:at(23.5,day:-1),end:at(24.5,day:-1),depth:.deep,editable:true,
        session:span(23.5,24.5,day:-1),realMinutes:60)
    night.parts=[PlannerBlockPart(id:"t",title:"Tarea",minutes:30)];night.distractionUses=[use("TikTok",23.99,120,day:-1)]
    var midnight=PlannerState(mode:.threeDays,anchor:at(0,day:-2),now:at(21.6),items:[night],calendar:utc)
    midnight.activity=[phone(23.99,24,"TikTok",day:-1),phone(0,0.02,"TikTok")]
    try checks.check("A focus use past midnight counts in each day only its own part, and blocks with task rows count",
        PlannerUsageDay.make(midnight,day:at(0,day:-1))?.focus.map(\.seconds)==[36] && PlannerUsageDay.make(midnight,day:at(0))?.focus.map(\.seconds)==[84])
    // Short uses add up before rounding: two of 31 s are 1 min, not 2.
    var short31=PlannerState(mode:.day,anchor:at(0),now:at(21.6),items:[],calendar:utc)
    short31.activity=[PlannerActivity(start:at(9),end:at(9.2),apps:[PlannerApp(name:"WhatsApp",minutes:1,iPhone:true,
        spans:[DateInterval(start:at(9),duration:31),DateInterval(start:at(9.1),duration:31)])],iPhone:true)]
    try checks.check("The day's iPhone total sums the uses' seconds before rounding",
        PlannerUsageDay.make(short31,day:at(0))?.minutes==1 && PlannerUsageDay.make(short31,day:at(0))?.uses==2)
    // The repeated hour at the end of summer time: 02:10 – 02:40 (the second 2 a.m.) is 30 minutes at 2 h.
    var madrid=Calendar(identifier:.gregorian);madrid.timeZone=TimeZone(identifier:"Europe/Madrid")!
    let fallDay=madrid.date(from:DateComponents(year:2026,month:10,day:25))!, second2=Date(timeIntervalSince1970:1792890600) // 2026-10-25 01:10 UTC
    var dst=PlannerState(mode:.day,anchor:fallDay,now:fallDay.addingTimeInterval(20*3600),items:[],calendar:madrid)
    dst.activity=[PlannerActivity(start:second2,end:second2.addingTimeInterval(1800),apps:[PlannerApp(name:"X",minutes:30,iPhone:true,
        spans:[DateInterval(start:second2,duration:1800)])],iPhone:true)]
    try checks.check("A use in the repeated hour of a DST change counts whole in its hour",
        PlannerUsageDay.make(dst,day:fallDay)?.hours[2]==30 && PlannerUsageDay.make(dst,day:fallDay)?.minutes==30)

    for dark in [false,true]{
        let view=PlannerView(state:shown);view.frame=NSRect(x:0,y:0,width:1040,height:820)
        var strip:Bool?
        view.onShowUsageStrip={strip=$0}
        let window=host(view,dark:dark);view.scroll(toHour:12)
        let index=1, rect=view.header.usageRect(index)
        try checks.check("Each used day shows «iPhone · total ▾» at its column's right (\(dark ? "dark":"light"))",
            rect != nil && view.header.usageRect(0) != nil && view.header.usageRect(2)==nil && rect!.maxX<=view.grid.geometry.columnX(index)+view.grid.geometry.columnWidth)
        try snapshot(view,root.appendingPathComponent("usage-\(dark ? "dark":"light")-three-days.png"))
        view.header.onUsage(index,rect!)
        try checks.check("«iPhone · total ▾» opens the day's use under it; the same button closes it",
            view.usageCard?.day==at(0,day:-1) && { view.header.onUsage(index,rect!);return view.usageCard==nil }())
        view.header.onUsage(index,rect!)
        try snapshot(view,root.appendingPathComponent("usage-\(dark ? "dark":"light")-day-detail.png"))
        var synced=shown;synced.activity.append(phone(22,22.5,"Safari",day:-1,distraction:false));view.update(synced)
        try checks.check("A sync while the day's use is open rebuilds it with the new total",view.usageCard?.usage.minutes==55)
        view.update(shown)
        view.setFrameSize(NSSize(width:1000,height:820))
        let narrow=PlannerView(state:shown);narrow.frame=NSRect(x:0,y:0,width:560,height:600);let small=host(narrow,dark:dark)
        try checks.check("A resize closes the day's use; a narrow column keeps the button with its total alone",
            view.usageCard==nil && narrow.grid.geometry.columnWidth<200 && narrow.header.usageText(1)=="25 min ▾" && narrow.header.usageRect(1) != nil)
        small.close()
        view.header.onUsage(index,view.header.usageRect(index)!)
        view.usageCard?.strip.performClick(nil)
        try checks.check("Its switch asks the caller to show the strip and closes the card",strip==true && view.usageCard==nil)
        window.close()
    }
}

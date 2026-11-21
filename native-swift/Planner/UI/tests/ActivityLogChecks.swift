import AppKit
@testable import PlannerUI

/// Noting past time from the strip or a free slot: work done, or the time lost on an app.
func activityLogChecks(_ root:URL,_ checks:Checks)throws{
    func span(_ from:Double,_ to:Double)->DateInterval{DateInterval(start:at(from),end:at(to))}
    // now is 13:30: the T3 Code stretch runs past it, the TikTok one ended.
    let work=PlannerActivity(start:at(11),end:at(14),apps:[PlannerApp(name:"T3 Code",minutes:150),
        PlannerApp(name:"TikTok",minutes:12,iPhone:true,distraction:true,spans:[span(11.2,11.3),span(11.35,11.45)]),
        PlannerApp(name:"Instagram",minutes:6,iPhone:true,distraction:true,spans:[span(12.5,12.6)])],
        distraction:[span(11.2,11.3),span(11.35,11.45),span(12.5,12.6)])
    let quiet=PlannerActivity(start:at(9),end:at(10),apps:[PlannerApp(name:"Xcode",minutes:60)])
    var day=state(.day,items:[]);day.activity=[quiet,work]
    let view=PlannerView(state:day);view.frame=NSRect(x:0,y:0,width:960,height:700)
    let window=host(view);view.scroll(toHour:9)
    let grid=view.grid
    var logged:[(Date,Date,String,PlannerLog)]=[]
    view.onLog={logged.append(($0,$1,$2,$3))}
    func titles(_ menu:NSMenu)->[String]{menu.items.map(\.title)}
    func run(_ menu:NSMenu,_ prefix:String){(menu.items.first{$0.title.hasPrefix(prefix)} as? PlannerMenuItem)?.run()}

    let menu=grid.activityMenu(work,at:at(12))
    try checks.check("A stretch offers «Apuntar trabajo…» over the grey gap at the click, all its gaps, and the lost runs",
        titles(menu)==["Apuntar trabajo… (11:27 – 12:30)","Apuntar trabajo en los 4 huecos… (2 h 12)",
            "Pérdida de tiempo · TikTok (11:12 – 11:27)","Pérdida de tiempo · Instagram (12:30 – 12:36)"])
    run(menu,"Pérdida de tiempo")
    try checks.check("«Pérdida de tiempo · TikTok» notes that run at once",
        logged.count==1 && logged[0].0==at(11.2) && logged[0].1==at(11.45) && logged[0].2=="TikTok" && logged[0].3 == .waste)
    try checks.check("Each app keeps its own hours: Instagram is never noted over TikTok's time",
        titles(grid.activityMenu(work,at:at(12.55))).filter{$0.hasPrefix("Pérdida")}==["Pérdida de tiempo · TikTok (11:12 – 11:27)","Pérdida de tiempo · Instagram (12:30 – 12:36)"])
    let many=PlannerActivity(start:at(8),end:at(8.9),apps:["TikTok","Instagram","WhatsApp","YouTube"].enumerated().map{
        PlannerApp(name:$0.element,minutes:5,distraction:true,spans:[span(8+Double($0.offset)*0.2,8.1+Double($0.offset)*0.2)])})
    try checks.check("Every distraction app of the stretch gets its option",titles(grid.activityMenu(many,at:at(8.05))).filter{$0.hasPrefix("Pérdida")}.count==4)
    try checks.check("A stretch without distraction offers its main app",
        titles(grid.activityMenu(quiet,at:at(9.5)))==["Apuntar trabajo… (9:00 – 10:00)","Pérdida de tiempo · Xcode (9:00 – 10:00)"])
    run(menu,"Apuntar trabajo")
    try checks.check("«Apuntar trabajo…» opens a draft over that gap that asks what was done",
        grid.draft?.start==at(11.45) && grid.draft?.end==at(12.5) && grid.draftLog == .work && grid.draftField.placeholderString=="¿Qué hiciste?"
        && grid.draftHint.text=="↵ apuntar · esc cancelar")
    grid.draftTitle="Ideación de vídeos";grid.commitDraft(more:true)
    try checks.check("↵ (even ⌘↵) notes it as work, never as a new block",
        logged.count==2 && logged[1].0==at(11.45) && logged[1].1==at(12.5) && logged[1].2=="Ideación de vídeos" && logged[1].3 == .work && grid.draft==nil)

    run(menu,"Apuntar trabajo en los")
    try checks.check("«Apuntar trabajo en los N huecos…» drafts the stretch (only its gaps are written)",
        grid.draft?.start==at(11) && grid.draft?.end==at(13.5) && grid.draftLog == .work)
    grid.endDraft()
    var withSession=day;withSession.items=[PlannerItem(id:"s",kind:.session,title:"Informe",start:at(12.8),end:at(13))]
    let sessionView=PlannerView(state:withSession);sessionView.frame=view.frame
    try checks.check("A session (blue) is not a gap either",sessionView.grid.workGaps(work).suffix(2)==[span(12.6,12.8),span(13,13.5)])
    try checks.check("«Apuntar trabajo aquí…» in a stretch takes the gap at the slot",grid.workRange(at:at(12.1))==span(11.45,12.5))

    // The iPhone's lane: what it was, and only the time lost; never work, and a free slot never takes its stretch.
    let phone=PlannerActivity(start:at(10),end:at(10.25),apps:[PlannerApp(name:"TikTok",minutes:14,iPhone:true,distraction:true,spans:[span(10,10.25)])],
        distraction:[span(10,10.25)],iPhone:true)
    var phoned=day;phoned.activity=[quiet,work,phone]
    let phoneView=PlannerView(state:phoned);phoneView.frame=view.frame
    let phoneWindow=host(phoneView)
    try checks.check("An iPhone stretch says what it was and offers only «Pérdida de tiempo»",
        titles(phoneView.grid.activityMenu(phone,at:at(10.1)))==["iPhone · 10:00 – 10:15 · 14 min","TikTok 14 min (distracción)","","Pérdida de tiempo · TikTok (10:00 – 10:15)"]
        && phoneView.grid.activityMenu(phone,at:at(10.1)).items.prefix(2).allSatisfy{!$0.isEnabled})
    let laneRects=phoneView.grid.geometry.activityRects(phoned.activity)
    let phoneRect=laneRects.first{$0.activity.iPhone}!.rect
    try checks.check("A click in a lane finds that lane's stretch, never the other device's",
        phoneView.grid.activity(at:NSPoint(x:phoneRect.midX,y:phoneRect.midY))?.iPhone==true
        && phoneView.grid.activity(at:NSPoint(x:phoneView.grid.geometry.activityX(0)+10,y:phoneRect.midY))==nil)
    let twice=PlannerActivity(start:at(10),end:at(10.2),apps:[PlannerApp(name:"TikTok",minutes:11,iPhone:true,distraction:true,spans:[span(10,10+5/60.0),span(10+6/60.0,10.2)])],
        distraction:[span(10,10.2)],iPhone:true)
    try checks.check("On the iPhone the lost time is the app's own use nearest the click, never the pause joined for drawing",
        titles(phoneView.grid.activityMenu(twice,at:at(10+8/60.0))).last=="Pérdida de tiempo · TikTok (10:06 – 10:12)")
    let calm=PlannerActivity(start:at(10),end:at(10.2),apps:[PlannerApp(name:"Notas",minutes:9,iPhone:true,spans:[span(10,10.05),span(10.1,10.2)])],iPhone:true)
    try checks.check("An iPhone stretch without distraction offers its main app's run at the click, not the whole bar",
        titles(phoneView.grid.activityMenu(calm,at:at(10.15))).last=="Pérdida de tiempo · Notas (10:06 – 10:12)")
    var mixed=day;mixed.activity=[work,PlannerActivity(start:at(12.7),end:at(12.75),apps:[PlannerApp(name:"TikTok",minutes:3,iPhone:true,distraction:true)],distraction:[span(12.7,12.75)],iPhone:true)]
    let mixedView=PlannerView(state:mixed);mixedView.frame=view.frame
    try checks.check("The Mac's work gaps leave out the iPhone's distraction, as saving does",
        mixedView.grid.workGaps(work).contains(span(12.6,12.7)) && mixedView.grid.workGaps(work).contains(span(12.75,13.5)))
    try checks.check("A free slot over iPhone use alone takes its half hour, never the iPhone's stretch",
        phoneView.grid.logRange(at:at(10.1))==span(10,10.5) && phoneView.grid.lostApp(at:at(10.1))=="TikTok")
    phoneWindow.close()

    // A free slot: the stretch under it, or the half hour from the slot; never the future.
    try checks.check("A free slot inside a stretch takes the stretch, up to now",grid.logRange(at:at(12.1))==span(11,13.5))
    try checks.check("A free slot without activity takes its half hour",grid.logRange(at:at(10.6))==span(10.5,11))
    try checks.check("A future slot notes nothing",grid.logRange(at:at(15))==nil)
    let free=NSPoint(x:grid.geometry.columnX(0)+grid.geometry.columnWidth*0.9,y:grid.geometry.y(hour:12.1))
    let context=grid.menu(for:mouse(.rightMouseDown,grid,free))!
    try checks.check("Right click on past free time adds «Apuntar trabajo aquí…» and «Apuntar pérdida de tiempo…»",
        titles(context).filter{$0.hasPrefix("Apuntar")}==["Apuntar trabajo aquí…","Apuntar pérdida de tiempo…"])
    run(context,"Apuntar pérdida")
    try checks.check("«Apuntar pérdida de tiempo…» drafts the stretch with its distraction app",
        grid.draftLog == .waste && grid.draftTitle=="TikTok" && grid.draft?.start==at(11) && grid.lostApp(at:at(12.55))=="Instagram")
    grid.commitDraft(more:false)
    try checks.check("↵ notes it as lost time",logged.count==3 && logged[2].2=="TikTok" && logged[2].3 == .waste)
    let strip=grid.geometry.activityRects(day.activity).first{$0.activity==work}!.rect
    let onStrip=NSPoint(x:strip.midX,y:grid.geometry.y(hour:11.25))
    try checks.check("The strip takes the hand and its right click is the stretch's menu",
        grid.pointerCursor(at:onStrip) == .pointingHand && titles(grid.menu(for:mouse(.rightMouseDown,grid,onStrip))!).first?.hasPrefix("Apuntar trabajo…")==true)
    grid.beginDraft(at(11),at(12),log:.work);try snapshot(view,root.appendingPathComponent("activity-log-draft.png"))
    grid.endDraft()
    try checks.check("A block draft after a log draft is a block again",{grid.beginDraft(at(15),at(16));defer{grid.endDraft()}
        return grid.draftLog==nil && grid.draftField.placeholderString=="Título" && grid.draftHint.text==PlannerDraftHint.create}())
    window.close()
}

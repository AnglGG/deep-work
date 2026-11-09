import AppKit
@testable import PlannerUI

/// «Lo hecho» in the calendar: app names on the block, the distraction highlighted, the card's rows and its link.
func distractionChecks(_ root:URL,_ checks:Checks)throws{
    var deep=sem
    deep.apps=[PlannerApp(name:"Xcode",minutes:62),PlannerApp(name:"TikTok",minutes:15,iPhone:true,distraction:true),PlannerApp(name:"Safari",minutes:8),PlannerApp(name:"Notas",minutes:3)]
    deep.distraction=[span(9+40/60.0,9+55/60.0)];deep.distractionSummary="15 de 115 min en TikTok"
    var shallow=mail
    shallow.apps=[PlannerApp(name:"Mail",minutes:40),PlannerApp(name:"TikTok",minutes:10,iPhone:true)]
    let parts=PlannerText.apps(deep)
    try checks.check("App line puts the distraction first, then the longest apps, three at most",
        parts.map(\.text)==["TikTok 15 min","Xcode 1 h 02","Safari 8 min"] && parts.map(\.distraction)==[true,false,false])
    try checks.check("A shallow block names its apps with nothing highlighted",PlannerText.apps(shallow).allSatisfy{!$0.distraction} && PlannerText.apps(shallow).first?.text=="Mail 40 min")
    try checks.check("Help tag lists the summary and every app with its device",
        PlannerText.breakdown(deep)=="Distracción: 15 de 115 min en TikTok\nXcode · 1 h 02\nTikTok · 15 min · iPhone · distracción\nSafari · 8 min\nNotas · 3 min")
    try checks.check("VoiceOver names the distraction",PlannerText.accessibility(deep,now:now,calendar:utc).contains("distracción 15 de 115 min en TikTok"))

    for dark in [false,true]{
        let view=PlannerView(state:state(.day,items:[deep,shallow,paper,call,meeting]));view.frame=NSRect(x:0,y:0,width:960,height:700)
        let window=host(view,dark:dark);view.scroll(toHour:8)
        let placement=view.grid.placements.first{$0.item.id=="sem"}!
        try checks.check("Distraction strips sit inside the deep block (\(dark ? "dark":"light"))",placement.distractions.count==1
            && placement.distractions[0].minX>=placement.frame.minX-0.5 && placement.distractions[0].maxX<=placement.frame.maxX+0.5
            && abs(placement.distractions[0].height-14)<1 && placement.reach.contains(placement.distractions[0]))
        try checks.check("The block's help tag carries «Lo hecho»",view.grid.itemViews["sem"]!.toolTip?.contains("TikTok · 15 min · iPhone · distracción")==true)
        try snapshot(view,root.appendingPathComponent("distraction-\(dark ? "dark":"light")-day.png"))
        var detail=PlannerBlockDetail(id:"sem",title:deep.title,when:"Lunes, 9 de noviembre · 9:00 – 11:00",color:Theme.deep,calendar:"Google · Personal")
        detail.done=deep.apps;detail.doneSummary=deep.distractionSummary
        view.detail={ $0=="sem" ? detail:nil }
        var allowed:[(String,String)]=[]
        view.onAllowApp={allowed.append(($0,$1))}
        view.showDetail("sem")
        let card=view.card!
        try checks.check("The card lists «Lo hecho» with one «Permitir aquí» per distraction",card.rows().contains{$0.row == .done} && card.allow.count==1
            && card.allow[0].frame.maxX<=PlannerBlockCard.width-8 && card.allow[0].frame.width>0)
        try snapshot(card,root.appendingPathComponent("distraction-\(dark ? "dark":"light")-card.png"))
        card.allow[0].performClick(nil)
        try checks.check("«Permitir aquí» sends the block and the app, and closes the card",allowed.count==1 && allowed[0]==("sem","TikTok") && view.card==nil)
        window.close()
    }
}

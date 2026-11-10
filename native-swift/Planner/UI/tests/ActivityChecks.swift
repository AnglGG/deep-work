import AppKit
@testable import PlannerUI

/// The day view's activity strip: what was really used, app by app, beside the planned blocks.
func activityChecks(_ root:URL,_ checks:Checks)throws{
    let used=[PlannerActivity(name:"T3 Code",start:at(8.5),end:at(9.66),category:.work),
              PlannerActivity(name:"TikTok",start:at(9.66),end:at(9.9),category:.distraction,iPhone:true),
              PlannerActivity(name:"Zen",start:at(9.9),end:at(10.4),category:.other),
              PlannerActivity(name:"Xcode",start:at(10.5),end:at(11.5),category:.work)]
    var day=state(.day,items:[sem,mail]);day.activity=used
    let plain=PlannerGeometry(state:state(.day,items:[sem,mail]),width:900)
    let strip=PlannerGeometry(state:day,width:900)
    let before=plain.placements([sem,mail],mode:.day).first{$0.item.id=="sem"}!.frame
    let after=strip.placements([sem,mail],mode:.day).first{$0.item.id=="sem"}!.frame
    try checks.check("The strip takes 112 pt plus 8 on the left of a wide day and the blocks keep their right edge",
        strip.activityWidth==112 && abs(after.minX-(before.minX+120))<0.5 && abs(after.maxX-before.maxX)<0.5)
    let rects=strip.activityRects(used)
    try checks.check("Each stretch sits on the strip at its hours, left of the blocks",rects.count==4
        && rects.allSatisfy{$0.rect.minX==strip.activityX && $0.rect.maxX<=after.minX-8+0.5}
        && abs(rects[0].rect.minY-(strip.y(at(8.5),day:0)+1))<0.5)
    try checks.check("No strip in 3 days or week, in a narrow day, or without activity",
        { var three=state(.threeDays);three.activity=used;return PlannerGeometry(state:three,width:900).activityWidth==0 }()
        && PlannerGeometry(state:day,width:380).activityWidth==0 && plain.activityWidth==0)
    try checks.check("The help tag says the app, its hours, minutes, kind and device",
        PlannerText.activity(used[1],utc)=="TikTok · 9:39 – 9:54 · 14 min · distracción · iPhone"
        && PlannerText.activity(used[0],utc)=="T3 Code · 8:30 – 9:39 · 1 h 10 · trabajo · Mac")
    for dark in [false,true]{
        let view=PlannerView(state:day);view.frame=NSRect(x:0,y:0,width:960,height:700)
        let window=host(view,dark:dark);view.scroll(toHour:8)
        let point=NSPoint(x:rects[0].rect.midX,y:rects[0].rect.midY)
        try checks.check("Hovering a stretch shows its help tag (\(dark ? "dark":"light"))",
            view.grid.view(view.grid,stringForToolTip:0,point:point,userData:nil).hasPrefix("T3 Code · 8:30"))
        try snapshot(view,root.appendingPathComponent("activity-\(dark ? "dark":"light")-day.png"))
        window.close()
    }
}

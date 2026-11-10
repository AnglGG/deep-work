import Foundation
import ActivityDomain

func timelineChecks(_ checks:Checks)throws{
    let t3="com.t3tools.t3code",tiktok="com.zhiliaoapp.musically",zen="app.zen-browser.zen"
    let day=DateInterval(start:at(0),end:at(600))
    func seg(_ list:[ActivitySegment])->[String]{list.map{"\($0.name)|\($0.category.rawValue)|\($0.device.rawValue)|\(Int(minutes($0.start.timeIntervalSince(at(0)))))-\(Int(minutes($0.end.timeIntervalSince(at(0)))))"}}

    // The day as it was: T3 Code, the phone on top of the open Mac, back to T3 Code, a browser.
    let day1=[mac(t3,0,60),phone(tiktok,40,52),mac(t3,61,90),mac(zen,90,100)]
    try checks.check("Timeline names each app with its category, and the iPhone wins over the open Mac",
        seg(ActivityTimeline.segments(day1,in:day))==["T3 Code|work|mac|0-40","TikTok|distraction|iphone|40-52","T3 Code|work|mac|52-90","zen|other|mac|90-100"])
    try checks.check("A pause under two minutes in the same app does not cut the stretch",
        seg(ActivityTimeline.segments([mac(t3,0,30),mac(t3,31.5,50)],in:day))==["T3 Code|work|mac|0-50"])
    try checks.check("A longer pause cuts it, so the gap reads as no activity",
        seg(ActivityTimeline.segments([mac(t3,0,30),mac(t3,35,50)],in:day)).count==2)
    try checks.check("Stretches are clipped to the range asked for",
        seg(ActivityTimeline.segments([mac(t3,-30,20),mac(zen,590,640)],in:day))==["T3 Code|work|mac|0-20","zen|other|mac|590-600"])
    var list=WorkList.standard;list.apps.append(DistractionApp(name:"Zen",bundleIDs:[zen]))
    try checks.check("The edited work list decides what is work",ActivityTimeline.segments([mac(zen,0,10)],in:day,work:list).first?.category == .work)
    try checks.check("Invisible marks in an app name are dropped",
        ActivityTimeline.segments([UsageInterval(device:.mac,bundleID:"net.whatsapp.WhatsApp",appName:"\u{200E}WhatsApp",start:at(0),end:at(5))],in:day).first?.name=="WhatsApp")
    try checks.check("Work list parses names and bundle IDs and refuses unknown words",
        (try? WorkList.parse("T3 Code, com.example.tool").get())?.apps.count==2 && (try? WorkList.parse("Cosa rara").get())==nil
        && (try? WorkList.parse(WorkList.standard.text).get())==WorkList.standard)
}

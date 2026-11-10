import Foundation
import ActivityDomain

func timelineChecks(_ checks:Checks)throws{
    let t3="com.t3tools.t3code",tiktok="com.zhiliaoapp.musically",zen="app.zen-browser.zen"
    let day=DateInterval(start:at(0),end:at(600))
    func seg(_ list:[ActivitySegment])->[String]{list.map{"\($0.name)|\($0.category.rawValue)|\($0.device.rawValue)|\(Int(minutes($0.start.timeIntervalSince(at(0)))))-\(Int(minutes($0.end.timeIntervalSince(at(0)))))"}}

    // The day as it was: T3 Code, the phone on top of the open Mac, back to T3 Code, a browser.
    let day1=[mac(t3,0,60),phone(tiktok,40,52),mac(t3,61,90),mac(zen,90,100)]
    try checks.check("Timeline names each app with its category, and the iPhone wins over the open Mac",
        seg(ActivityTimeline.segments(day1,in:day))==["t3code|work|mac|0-40","TikTok|distraction|iphone|40-52","t3code|work|mac|52-90","zen|work|mac|90-100"])
    try checks.check("A pause under two minutes in the same app does not cut the stretch",
        seg(ActivityTimeline.segments([mac(t3,0,30),mac(t3,31.5,50)],in:day))==["t3code|work|mac|0-50"])
    try checks.check("A longer pause cuts it, so the gap reads as no activity",
        seg(ActivityTimeline.segments([mac(t3,0,30),mac(t3,35,50)],in:day)).count==2)
    try checks.check("Stretches are clipped to the range asked for",
        seg(ActivityTimeline.segments([mac(t3,-30,20),mac(zen,590,640)],in:day))==["t3code|work|mac|0-20","zen|work|mac|590-600"])
    let list=DistractionList(apps:[DistractionApp(name:"Zen",bundleIDs:[zen])])
    try checks.check("Everything is work except the edited distraction list",ActivityTimeline.segments([mac(zen,0,10),mac(t3,10,20)],in:day,distractions:list).map(\.category)==[.distraction,.work])
    try checks.check("Invisible marks in an app name are dropped",
        ActivityTimeline.segments([UsageInterval(device:.mac,bundleID:"com.example.Chat",appName:"\u{200E}Chat",start:at(0),end:at(5))],in:day).first?.name=="Chat")
    try checks.check("A release tag at the end of a name is dropped",
        ActivityTimeline.segments([UsageInterval(device:.mac,bundleID:t3,appName:"T3 Code (Beta)",start:at(0),end:at(5))],in:day).first?.name=="T3 Code")
    // Stretches of use: app switches stay in one stretch until a pause over 10 minutes; ones under 10 are left out.
    let busy=ActivityTimeline.segments([mac(t3,0,20),mac(zen,20,22),phone(tiktok,22,30),mac(t3,30,50),mac(zen,62,74),mac(t3,90,95)],in:day)
    let blocks=ActivityTimeline.blocks(busy)
    try checks.check("Switching apps every few minutes reads as one stretch with its apps by time used",
        blocks.count==2 && Int(minutes(blocks[0].end.timeIntervalSince(blocks[0].start)))==50
        && blocks[0].apps.map{"\($0.name)|\(Int(minutes($0.seconds)))|\($0.device.rawValue)"}==["t3code|40|mac","TikTok|8|iphone","zen|2|mac"]
        && blocks[1].apps.map(\.name)==["zen"])
    try checks.check("A stretch keeps when its distraction happened",
        blocks[0].distraction.map{"\(Int(minutes($0.start.timeIntervalSince(at(0)))))-\(Int(minutes($0.end.timeIntervalSince(at(0)))))"}==["22-30"] && blocks[1].distraction.isEmpty)
    try checks.check("WhatsApp is a distraction by default",
        ActivityTimeline.segments([mac("net.whatsapp.WhatsApp",0,5)],in:day).first?.category == .distraction)
}

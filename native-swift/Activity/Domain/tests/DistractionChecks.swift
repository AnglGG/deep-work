import Foundation
import ActivityDomain

func distractionChecks(_ checks:Checks)throws{
    let tiktok="com.zhiliaoapp.musically",instagram="com.burbn.instagram"
    func span(_ a:Double,_ b:Double)->DateInterval{DateInterval(start:at(a),end:at(b))}
    func named(_ name:String,_ report:DistractionReport)->DistractionReport.App?{report.apps.first{$0.name==name}}

    // Summary of a deep session: «25 de 60 min en TikTok/Instagram».
    let worked=[span(0,30),span(40,70)]
    let intervals=[phone(tiktok,5,20),phone(instagram,45,55),mac("com.apple.dt.Xcode",0,70),phone(tiktok,30,40),
                   UsageInterval(device:.mac,bundleID:"maccatalyst.\(tiktok)",start:at(60),end:at(62))]
    let report=DistractionReport(spans:worked,intervals:intervals)
    try checks.check("Report counts distraction only inside the worked spans",minutes(report.distracted)==27 && minutes(report.total)==60)
    try checks.check("Summary names the distraction apps longest first",report.summary=="27 de 60 min en TikTok/Instagram")
    try checks.check("Mac app minus the overlapping iPhone time; names from the list or the Mac",
        minutes(named("TikTok",report)!.seconds)==17 && minutes(named("Instagram",report)!.seconds)==10 && named("Xcode",report).map{minutes($0.seconds)}==35)
    try checks.check("A Catalyst copy on the Mac is the same distraction app",named("TikTok",report)!.distraction && report.apps.filter{$0.name=="TikTok"}.count==1)
    try checks.check("Distraction spans are merged and sorted for painting",report.spans==[span(5,20),span(45,55),span(60,62)])
    try checks.check("Each distraction use keeps its app, device and own hours, by start",
        report.uses.map(\.name)==["TikTok","Instagram","TikTok"] && report.uses.map(\.iPhone)==[true,true,false]
        && report.uses.map{DateInterval(start:$0.start,end:$0.end)}==[span(5,20),span(45,55),span(60,62)] && allowedUses(worked,intervals,tiktok))

    let allowed=DistractionReport(spans:worked,intervals:intervals,allowed:[tiktok])
    try checks.check("An app allowed for the block is named but not a distraction",minutes(allowed.distracted)==10 && named("TikTok",allowed)?.distraction==false
        && allowed.summary=="10 de 60 min en Instagram")
    let shallow=DistractionReport(spans:worked,intervals:intervals,deep:false)
    try checks.check("A shallow block names the apps and marks no distraction",shallow.distracted==0 && shallow.summary==nil && named("TikTok",shallow)!.seconds>0)
    let clean=DistractionReport(spans:worked,intervals:[mac("com.apple.dt.Xcode",0,70)])
    try checks.check("Without distraction there is no summary",clean.summary==nil && clean.spans.isEmpty)
    var edited=DistractionList.standard;edited.apps.removeAll{$0.name=="Instagram"};edited.apps.append(DistractionApp(name:"WhatsApp",bundleIDs:["net.whatsapp.WhatsApp"]))
    let custom=DistractionReport(spans:worked,intervals:intervals+[phone("net.whatsapp.WhatsApp",65,68)],list:edited)
    try checks.check("The edited list decides what is a distraction",named("Instagram",custom)?.distraction==false && named("WhatsApp",custom)?.distraction==true)
    try checks.check("Unknown iPhone apps get a readable name",UsageNames.name(bundleID:"es.lacaixa.mobile.imaginBank",appName:nil)=="imaginBank"
        && UsageNames.name(bundleID:"net.whatsapp.WhatsApp",appName:nil)=="WhatsApp")
    let unnamed=UsageNames.named([UsageInterval(device:.mac,bundleID:"com.t3tools.t3code",start:Date(timeIntervalSince1970:0),end:Date(timeIntervalSince1970:60)),
        UsageInterval(device:.mac,bundleID:"com.t3tools.t3code",appName:"T3 Code (Beta)",start:Date(timeIntervalSince1970:60),end:Date(timeIntervalSince1970:120))])
    try checks.check("An interval recorded without its name takes the app's name, so one app has one name",unnamed.map(\.appName)==["T3 Code (Beta)","T3 Code (Beta)"])

    // Alert rule: threshold since the session start or the last answer.
    let start=at(0)
    try checks.check("No alert below the threshold",DistractionAlert.due(since:start,now:at(10),intervals:[phone(tiktok,5,6.4)])==nil)
    let alert=DistractionAlert.due(since:start,now:at(10),intervals:[phone(tiktok,5,6),phone(instagram,7,7.6)])
    try checks.check("Short uses add up to the threshold and the alert names the longest app",alert?.name=="TikTok" && alert.map{Int($0.seconds)}==96 && alert?.iPhone==true)
    try checks.check("Alert wording says how late the iPhone use is",alert?.text(now:at(10))=="iPhone · TikTok · 2 min"
        && alert?.text(now:at(20))=="iPhone · TikTok · 2 min · hace 12 min")
    try checks.check("After an alert only new distraction counts",DistractionAlert.due(since:at(10),now:at(12),intervals:[phone(tiktok,5,6),phone(instagram,7,7.6)])==nil)
    try checks.check("Allowed apps never alert",DistractionAlert.due(since:start,now:at(10),intervals:[phone(tiktok,1,9)],allowed:["com.ss.iphone.ugc.Ame","com.zhiliaoapp.musically"])==nil)
    try checks.check("Paused time never counts toward an alert",DistractionAlert.due(spans:[span(0,3),span(8,10)],now:at(10),intervals:[phone(tiktok,3,8)])==nil
        && DistractionAlert.due(spans:[span(0,3),span(8,10)],now:at(10),intervals:[phone(tiktok,2,9)])?.seconds==120)
    let macAlert=DistractionAlert.due(since:start,now:at(4),intervals:[UsageInterval(device:.mac,bundleID:"com.google.ios.youtube",appName:"YouTube",start:at(1),end:at(3))])
    try checks.check("A Mac distraction alerts without the iPhone prefix",macAlert?.text(now:at(4))=="YouTube · 2 min" && macAlert?.bundleIDs==["com.google.ios.youtube"])
    let parsed=DistractionList.parse("tiktok, Instagram\n com.ejemplo.Juego ;; maccatalyst.com.burbn.instagram")
    try checks.check("Ajustes reads names and bundle IDs, without duplicates",(try? parsed.get())?.apps.map{$0.name}==["TikTok","Instagram","Juego"]
        && (try? parsed.get())?.apps[2].bundleIDs==["com.ejemplo.Juego"])
    try checks.check("Ajustes refuses an unknown name and says why",DistractionList.parse("TikTok, Candy Crush") == Result<DistractionList,DistractionListError>.failure(DistractionListError(word:"Candy Crush"))
        && DistractionListError(word:"Candy Crush").message.contains("bundle ID"))
    try checks.check("The list text round-trips",(try? DistractionList.parse(DistractionList.standard.text).get())==DistractionList.standard
        && (try? DistractionList.parse("").get())?.apps.isEmpty==true)
    try checks.check("A custom app comes back as its bundle ID and parses again",(try? parsed.get())?.text=="TikTok, Instagram, com.ejemplo.Juego"
        && (try? DistractionList.parse((try? parsed.get())?.text ?? "").get())==(try? parsed.get()))
}

/// An app allowed for the block leaves no use behind.
func allowedUses(_ worked:[DateInterval],_ intervals:[UsageInterval],_ allowed:String)->Bool{
    DistractionReport(spans:worked,intervals:intervals,allowed:[allowed]).uses.map(\.name)==["Instagram"]
}

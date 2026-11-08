import Foundation
import ActivityDomain

func attributionChecks(_ checks:Checks)throws{
    let b1=UsageBlock(id:"b1",start:at(0),end:at(120)),b2=UsageBlock(id:"b2",start:at(120),end:at(180)),b3=UsageBlock(id:"b3",start:at(300),end:at(360))
    func block(_ result:UsageAttribution,_ id:String)->BlockUsage{result.blocks.first{$0.blockID==id}!}
    func apps(_ list:[AppUsage])->[String:Double]{Dictionary(uniqueKeysWithValues:list.map{($0.bundleID,minutes($0.seconds))})}

    let first=UsageAttribution(sessions:[UsageSession(id:"s1",blockID:"b1",start:at(0),end:at(100))],blocks:[b1,b2],
        intervals:[mac("editor",0,130),phone("social",30,45),phone("social",110,140),mac("browser",200,210)])
    try checks.check("Real is session time minus iPhone inside it",minutes(block(first,"b1").real)==85)
    try checks.check("iPhone in the session and iPhone starting in the block count for the block",minutes(block(first,"b1").iphone)==45 && minutes(block(first,"b2").iphone)==0)
    try checks.check("Mac outside a session is «sin sesión» per app, without the overlapping iPhone",apps(block(first,"b1").withoutSession)==["editor":10] && block(first,"b2").withoutSession.isEmpty)
    try checks.check("Mac outside sessions and blocks is «sin planificar»",apps(first.unplanned)==["browser":10])
    let inside=UsageAttribution(sessions:[UsageSession(id:"s0",blockID:"b1",start:at(0),end:at(60))],blocks:[b1],intervals:[mac("editor",0,60)])
    try checks.check("Mac inside a session counts as work, never as «sin sesión»",minutes(block(inside,"b1").real)==60 && block(inside,"b1").withoutSession.isEmpty && inside.unplanned.isEmpty)

    let byID=UsageAttribution(sessions:[UsageSession(id:"s2",blockID:"b1",start:at(0),end:at(150)),UsageSession(id:"s3",blockID:"b3",start:at(160),end:at(170)),
                                        UsageSession(id:"s4",blockID:nil,start:at(172),end:at(178))],blocks:[b1,b2,b3],intervals:[phone("social",173,175)])
    try checks.check("An overrun still belongs to its block",minutes(block(byID,"b1").real)==150)
    try checks.check("Real is assigned by block id, never by matching hours",minutes(block(byID,"b3").real)==10 && minutes(block(byID,"b2").real)==0)
    try checks.check("A session without block adds no real and its iPhone is not unsessioned",byID.blocks.allSatisfy{$0.iphone==0} && minutes(block(byID,"b2").real)==0)

    let consecutive=UsageAttribution(sessions:[],blocks:[b1,b2],intervals:[phone("a",110,120),phone("b",120,135)])
    try checks.check("Back-to-back iPhone uses keep their own start block",minutes(block(consecutive,"b1").iphone)==10 && minutes(block(consecutive,"b2").iphone)==15)
    let overlapping=UsageAttribution(sessions:[],blocks:[b1,b2],intervals:[phone("a",110,130),phone("b",115,140)])
    try checks.check("Overlapping iPhone uses are not counted twice",minutes(block(overlapping,"b1").iphone)+minutes(block(overlapping,"b2").iphone)==30)
    let free=UsageAttribution(sessions:[],blocks:[b1,b2,b3],
        intervals:[phone("social",100,110),phone("game",120,126),phone("social",170,190),mac("editor",60,80),mac("browser",115,125),phone("social",310,320)])
    try checks.check("Without session a block accumulates no real, only iPhone",free.blocks.allSatisfy{$0.real==0} && minutes(block(free,"b3").iphone)==10)
    try checks.check("iPhone starting exactly at a boundary belongs to the later block only",minutes(block(free,"b1").iphone)==10 && minutes(block(free,"b2").iphone)==26)
    try checks.check("Adjacent blocks split Mac time without sharing it",apps(block(free,"b1").withoutSession)==["editor":20,"browser":5] && block(free,"b2").withoutSession.isEmpty)
    try checks.check("Blocks keep their input order",free.blocks.map(\.blockID)==["b1","b2","b3"])
}

func totalsChecks(_ checks:Checks)throws{
    let intervals=[mac("editor",0,60),mac("browser",60,90),mac("editor",90,100),phone("social",30,45),phone("social",40,50),
                   UsageInterval(device:.iphone,bundleID:"game",start:at(0,day:1),end:at(30,day:1)),mac("editor",870,930),
                   UsageInterval(device:.iphone,bundleID:"game",start:at(0,day:-1),end:at(30,day:-1))]
    let day=UsageTotals.day(containing:at(60),intervals:intervals,calendar:utc)
    try checks.check("Daily totals per app clip at midnight and remove the iPhone overlap from Mac",day.apps.map{"\($0.device.rawValue):\($0.bundleID):\(minutes($0.seconds))"}==["mac:editor:80.0","mac:browser:30.0","iphone:social:20.0"])
    try checks.check("Daily totals per device never double count Mac and iPhone",minutes(day.devices[.mac]!)==110 && minutes(day.devices[.iphone]!)==20 && minutes(day.combined)==130)
    let week=UsageTotals.week(containing:at(60),intervals:intervals,calendar:utc)
    try checks.check("Weekly totals cover Monday to Sunday only",week.range.start==utc.startOfDay(for:at(0)) && minutes(week.devices[.mac]!)==140 && minutes(week.devices[.iphone]!)==50 && minutes(week.combined)==190)
}

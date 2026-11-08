import Foundation
import ActivityDomain

func logChecks(_ root:URL,_ checks:Checks)throws{
    func fresh(_ name:String)throws->(URL,MacUsageLog){
        let directory=root.appendingPathComponent(name);try? FileManager.default.removeItem(at:directory)
        return (directory,try MacUsageLog(directory:directory,calendar:utc,now:at(0)))
    }
    func spans(_ log:MacUsageLog,_ to:Double=24*60)throws->[[Double]]{
        try log.intervals(from:at(-60),to:at(to)).map{[($0.start.timeIntervalSince(at(0)))/60,($0.end.timeIntervalSince(at(0)))/60]}
    }

    var (_,log)=try fresh("switch")
    try log.resume(editor,at:at(0))
    try log.frontmostChanged(browser,at:at(10),lastInput:at(10))
    try log.frontmostChanged(browser,at:at(12),lastInput:at(12))
    try log.tick(at:at(20),lastInput:at(19))
    let switched=try log.intervals(from:at(0),to:at(60))
    try checks.check("Foreground change closes the previous app interval",switched.count==2 && switched[0].bundleID==editor.bundleID && switched[0].end==at(10) && switched[0].appName=="Editor")
    try checks.check("Re-activating the same app keeps one open interval",switched[1].start==at(10) && switched[1].end==at(20))
    let stored=try JSONSerialization.jsonObject(with:JSONEncoder().encode(switched[0])) as! [String:Any]
    try checks.check("Stores only device, app and times (no window titles or URLs)",stored.keys.sorted()==["appName","bundleID","device","end","start"])

    (_,log)=try fresh("merge")
    try log.resume(editor,at:at(0))
    try log.frontmostChanged(nil,at:at(5),lastInput:at(5))
    try log.frontmostChanged(editor,at:at(5),lastInput:at(5))
    try log.frontmostChanged(browser,at:at(9),lastInput:at(9))
    try checks.check("Contiguous intervals of one app merge",try spans(log,9)==[[0,9]])

    (_,log)=try fresh("idle")
    try log.resume(editor,at:at(0))
    try log.tick(at:at(3),lastInput:at(3))
    try log.tick(at:at(7.9),lastInput:at(3))
    try checks.check("Under 5 min without input still counts",try spans(log)==[[0,7.9]])
    try log.tick(at:at(8.5),lastInput:at(3))
    try checks.check("After 5 min without input the interval ends at the last input",try spans(log)==[[0,3]])
    try log.tick(at:at(20),lastInput:at(3))
    try log.frontmostChanged(browser,at:at(25),lastInput:at(3))
    try checks.check("Idle time never counts, also across app switches",try spans(log)==[[0,3]])
    try log.tick(at:at(31),lastInput:at(30))
    try log.tick(at:at(33),lastInput:at(33))
    let afterIdle=try log.intervals(from:at(0),to:at(60))
    try checks.check("Input after idle resumes the foreground app from that input",afterIdle.count==2 && afterIdle[1].bundleID==browser.bundleID && afterIdle[1].start==at(30) && afterIdle[1].end==at(33))

    (_,log)=try fresh("sleep")
    try log.resume(editor,at:at(0))
    try log.suspend(at:at(10),lastInput:at(9))
    try log.frontmostChanged(browser,at:at(20),lastInput:at(20))
    try log.tick(at:at(30),lastInput:at(30))
    try checks.check("Sleep or lock ends the interval and nothing counts while suspended",try spans(log)==[[0,10]])
    try log.resume(nil,at:at(40))
    try log.tick(at:at(41),lastInput:at(41))
    let woke=try log.intervals(from:at(0),to:at(60))
    try checks.check("Wake resumes the last foreground app",woke.count==2 && woke[1].bundleID==browser.bundleID && woke[1].start==at(40) && woke[1].end==at(41))
    try log.suspend(at:at(42),lastInput:at(41))
    try log.resume(nil,at:at(50))
    try log.tick(at:at(56),lastInput:at(41))
    try checks.check("Wake without input is cut by the idle rule",try spans(log)==[[0,10],[40,42]])

    var directory:URL
    (directory,log)=try fresh("restart")
    try log.resume(editor,at:at(0))
    try log.tick(at:at(4),lastInput:at(4))
    log=try MacUsageLog(directory:directory,calendar:utc,now:at(30))
    try checks.check("Restart keeps the open interval up to its last checkpoint",try spans(log)==[[0,4]] && !FileManager.default.fileExists(atPath:directory.appendingPathComponent("open.json").path))
    try log.resume(browser,at:at(30))
    try log.suspend(at:at(35),lastInput:at(35))
    log=try MacUsageLog(directory:directory,calendar:utc,now:at(40))
    try checks.check("Closed intervals survive restart unchanged",try spans(log)==[[0,4],[30,35]])

    (directory,log)=try fresh("midnight")
    try log.resume(editor,at:at(14*60))
    try log.tick(at:at(15*60+10),lastInput:at(15*60+10))
    try log.suspend(at:at(15*60+10),lastInput:at(15*60+10))
    let files=try FileManager.default.contentsOfDirectory(atPath:directory.path).sorted()
    try checks.check("Intervals split at midnight into per-day JSON files",files==["2026-11-09.json","2026-11-10.json"])
    try checks.check("Per-day files read back as one span",try spans(log,48*60)==[[840.0,900.0],[900.0,910.0]])

    directory=root.appendingPathComponent("retention");try? FileManager.default.removeItem(at:directory)
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    for name in ["2026-08-10.json","2026-08-11.json","2026-10-30.json","notes.txt"]{try Data("[]".utf8).write(to:directory.appendingPathComponent(name))}
    _=try MacUsageLog(directory:directory,calendar:utc,now:at(0))
    try checks.check("Retention keeps 90 days of day files and nothing unrelated is touched",try FileManager.default.contentsOfDirectory(atPath:directory.path).sorted()==["2026-08-11.json","2026-10-30.json","notes.txt"])
}

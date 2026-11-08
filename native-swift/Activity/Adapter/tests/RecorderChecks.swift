import Foundation
import AppKit
import ActivityAdapter

func recorderChecks(_ root:URL,_ checks:Checks)throws{
    let directory=root.appendingPathComponent("recorder");try? FileManager.default.removeItem(at:directory)
    var now=at(0),idle:TimeInterval=0,front:UsageApp?=UsageApp(bundleID:"com.example.editor",name:"Editor")
    let workspace=NotificationCenter(),system=NotificationCenter()
    let log=try MacUsageLog(directory:directory,calendar:utc,now:now)
    let recorder=MacUsageRecorder(log:log,clock:{now},secondsSinceInput:{idle},frontmostApp:{front},workspaceNotifications:workspace,systemNotifications:system)
    func recorded()throws->[String]{spans(try log.intervals(from:at(-60),to:at(600)))}
    func post(_ center:NotificationCenter,_ name:Notification.Name,_ minute:Double){now=at(minute);center.post(name:name,object:nil)}

    recorder.start()
    front=UsageApp(bundleID:"com.example.browser",name:"Browser")
    post(workspace,NSWorkspace.didActivateApplicationNotification,10)
    try checks.check("App activation closes the previous app",try recorded()==["com.example.editor:0-10"])
    now=at(20);recorder.poll()
    now=at(30);idle=6*60;recorder.poll()
    try checks.check("Polled idle over 5 min ends the interval at the last input",try recorded()==["com.example.editor:0-10","com.example.browser:10-24"])
    now=at(40);idle=0;recorder.poll()
    post(workspace,NSWorkspace.willSleepNotification,45)
    post(system,Notification.Name("com.apple.screenIsLocked"),46)
    post(workspace,NSWorkspace.didWakeNotification,50)
    now=at(55);recorder.poll()
    try checks.check("Sleep ends the interval; wake while still locked records nothing",try recorded()==["com.example.editor:0-10","com.example.browser:10-24","com.example.browser:40-45"])
    post(system,Notification.Name("com.apple.screenIsUnlocked"),60)
    post(workspace,NSWorkspace.sessionDidResignActiveNotification,62)
    post(workspace,NSWorkspace.sessionDidBecomeActiveNotification,65)
    post(workspace,NSWorkspace.screensDidSleepNotification,67)
    post(workspace,NSWorkspace.screensDidWakeNotification,68)
    now=at(70);recorder.stop()
    try checks.check("Unlock, session switch and screen sleep suspend and resume recording",try recorded().suffix(3)==["com.example.browser:60-62","com.example.browser:65-67","com.example.browser:68-70"])
    post(workspace,NSWorkspace.didActivateApplicationNotification,80)
    now=at(90);recorder.poll()
    try checks.check("Stop removes observers and polling",try recorded().count==6 && !recorder.isRecording && recorder.lastError==nil)
    try checks.check("Idle is polled at most every 30 s",MacUsageRecorder.pollInterval==30)
}

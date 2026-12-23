import Foundation
import AppKit
import Infrastructure
import Sessions
import Contracts

let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
let root=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
let checks=Checks();var errorText=""
do{
    if CommandLine.arguments.contains("--load-only"){try loadChecks(checks)}
    else if CommandLine.arguments.contains("--stories"){try outboxRuleChecks(root,checks);try roomCacheChecks(root,checks);try seriesOnceChecks(root,checks);try outboxStoryChecks(root,checks)}
    else if CommandLine.arguments.contains("--replay"){try restoredReplay(root,checks)}
    else if CommandLine.arguments.contains("--restore"){
        let document=CompatibleDocument.open(directory:root.appendingPathComponent("document"))
        let sessions=try makeSessions(storage:document.sessions(),clock:Clock())
        try checks.check("Restore queue in new process",try document.calendarDeletions().loadDeletions().count==3)
        try checks.check("Restore session and independent settings",try sessions.records().count==1 && document.soundSettings().load()["volume"] == .integer(17) && document.calendarSettings().load()["calendarVisibleIDs"] == .array([]))
    }else{try boundaryChecks(checks);try googleChecks(checks);try googleBlockChecks(checks);try googleRoomChecks(checks);try persistenceChecks(root,checks);try durableReplayChecks(root,checks);try backgroundWriteChecks(root,checks);try backgroundBlockChecks(root,checks);try backgroundUndoChainChecks(root,checks);try syncResilienceChecks(root,checks);try loadChecks(checks);try outboxRuleChecks(root,checks);try roomCacheChecks(root,checks);try seriesOnceChecks(root,checks);try outboxStoryChecks(root,checks)}
}catch{errorText=String(describing:error)}
let report:[String:Any]=["passed":errorText.isEmpty,"checks":checks.values,"error":errorText,
    "verification":["becameActive":app.isActive],"windowCountVisible":app.windows.filter(\.isVisible).count,
    "nativeAudio":["outputMuted":true],"EventKit":"real adapter compiled; backend fixture injected; no store or permission request"]
let name=CommandLine.arguments.contains("--replay") ? "native-replay.json":CommandLine.arguments.contains("--restore") ? "native-restore.json":"native-module.json"
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent(name))
if !errorText.isEmpty{fputs(errorText+"\n",stderr);exit(1)}

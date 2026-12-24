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
    else if CommandLine.arguments.contains("--stories"){try outboxRuleChecks(root,checks);try roomCacheChecks(root,checks);try seriesOnceChecks(root,checks);try seriesWholeChecks(root,checks);try outboxStoryChecks(root,checks)}
    else if CommandLine.arguments.contains("--replay"){try restoredReplay(root,checks)}
    else if CommandLine.arguments.contains("--restore"){
        let document=CompatibleDocument.open(directory:root.appendingPathComponent("document"))
        let sessions=try makeSessions(storage:document.sessions(),clock:Clock())
        try checks.check("Restore queue in new process",try document.calendarDeletions().loadDeletions().count==3)
        try checks.check("Restore session and independent settings",try sessions.records().count==1 && document.soundSettings().load()["volume"] == .integer(17) && document.calendarSettings().load()["calendarVisibleIDs"] == .array([]))
    }else{
        // The longest first, and no section leans on another.
        try inTurns([
            ("historias-solo",{try outboxStoryChecks(root,checks,calm:[true])}),
            ("historias-google",{try outboxStoryChecks(root,checks,calm:[false])}),
            ("sync-resilience",{try syncResilienceChecks(root,checks)}),
            ("google",{try googleChecks(checks)}),
            ("mac-calendars",{try backgroundCalendarsChecks(root,checks)}),
            ("background-writes",{try backgroundWriteChecks(root,checks)}),
            ("background-blocks",{try backgroundBlockChecks(root,checks)}),
            ("background-undo-chain",{try backgroundUndoChainChecks(root,checks)}),
            ("load",{try loadChecks(checks)}),
            ("google-blocks",{try googleBlockChecks(checks)}),
            ("google-rooms",{try googleRoomChecks(checks)}),
            ("guests",{try guestChecks(root,checks)}),
            ("persistence",{try persistenceChecks(root,checks)}),
            ("durable-replay",{try durableReplayChecks(root,checks)}),
            ("outbox-rules",{try outboxRuleChecks(root,checks)}),
            ("room-cache",{try roomCacheChecks(root,checks)}),
            ("late-reading",{try lateReadingChecks(root,checks);try crossedReadingChecks(root,checks)}),
            ("series-once",{try seriesOnceChecks(root,checks)}),
            ("series-whole",{try seriesWholeChecks(root,checks)}),
            ("meet-taken-back",{try meetTakenBackChecks(root,checks);try meetUndoneChecks(root,checks)}),
            ("boundary",{try boundaryChecks(checks)}),
        ]){checks.values.count}
    }
}catch{errorText=String(describing:error)}
let report:[String:Any]=["passed":errorText.isEmpty,"checks":checks.values,"error":errorText,
    "verification":["becameActive":app.isActive],"windowCountVisible":app.windows.filter(\.isVisible).count,
    "nativeAudio":["outputMuted":true],"EventKit":"real adapter compiled; backend fixture injected; no store or permission request"]
let name=CommandLine.arguments.contains("--replay") ? "native-replay.json":CommandLine.arguments.contains("--restore") ? "native-restore.json":reportName
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent(name))
if !errorText.isEmpty{fputs(errorText+"\n",stderr);exit(1)}

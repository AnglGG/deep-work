import Foundation
import AppKit

let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
let root=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
let checks=Checks();var errorText=""
do{try executionChecks(checks);try kindTitleChecks(checks);try deletionRecoveryChecks(checks);try workBudgetChecks(checks);try dateParsingChecks(checks);try selectionChecks(checks);try scheduleChecks(checks);try ledgerChecks(checks);try legacyChecks(checks);try historyChecks(checks);try segmentUndoChecks(checks);try legacyMarkerChecks(checks);try blockEditorChecks(checks);try backgroundWriteChecks(checks);try meetingChecks(checks);try conflictChoiceChecks(checks)}catch{errorText=String(describing:error)}
let report:[String:Any]=["passed":errorText.isEmpty,"checks":checks.values,"error":errorText,
    "verification":["becameActive":app.isActive],"windowCountVisible":app.windows.filter(\.isVisible).count,
    "nativeAudio":["outputMuted":true],"services":"in-memory fixtures; no EventKit/audio engines created"]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty{fputs(errorText+"\n",stderr);exit(1)}

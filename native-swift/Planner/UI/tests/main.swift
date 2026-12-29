import Foundation
import AppKit
@testable import PlannerUI

let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
let root=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
let checks=Checks();var errorText=""
// Everything but `dayLookChecks` measures the usual scale, whatever its data; that one, what short blocks do to it.
PlannerGeometry.airy=false
do{try logicChecks(checks);try paletteChecks(checks);try interactionChecks(checks);try visualChecks(root,checks);try cieloChecks(root,checks);try dayLookChecks(root,checks);try weekLookChecks(root,checks);try blockChecks(root,checks);try doneTaskChecks(root,checks);try deadlineChecks(root,checks);try blockBandChecks(root,checks);try cardAuditChecks(root,checks);try roundFourChecks(root,checks);try roundFiveChecks(root,checks);try roundSixChecks(root,checks);try roundSevenChecks(root,checks);try roundEightChecks(root,checks);try roundNineChecks(root,checks);try roundTenChecks(root,checks);try roundElevenChecks(root,checks);try popoverChecks(checks)}catch{errorText=String(describing:error)}
let report:[String:Any]=["passed":errorText.isEmpty && checks.failed==0,"checks":checks.values,"error":errorText,
    "verification":["becameActive":app.isActive],"windowCountVisible":app.windows.filter(\.isVisible).count,
    "nativeAudio":["outputMuted":true],"services":"pure presentation; synthetic items and events in hidden borderless windows; private pasteboard"]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty{fputs(errorText+"\n",stderr);exit(1)}

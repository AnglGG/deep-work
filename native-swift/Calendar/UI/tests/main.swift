import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
let root=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
let checks=Checks();var errorText=""
do{
    try settingsChecks(root,checks)
}catch{errorText=String(describing:error)}
let report:[String:Any]=["passed":errorText.isEmpty,"checks":checks.values,"error":errorText,
    "verification":["becameActive":app.isActive],"windowCountVisible":app.windows.filter(\.isVisible).count,
    "nativeAudio":["outputMuted":true],"services":"in-memory fixture; no EventKit or audio engine instantiated"]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty{fputs(errorText+"\n",stderr);exit(1)}

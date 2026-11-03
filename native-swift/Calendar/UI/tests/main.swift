import AppKit
import Sessions
import CalendarDomain
@testable import CalendarUI

let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
let root=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
let checks=Checks();var errorText=""
do{
    let storage=MemorySettings(),service=Service(),clock=Clock(),sessions=try makeSessions(storage:MemorySessions(),clock:Clock())
    service.events=[event()];let calendar=try controller(storage,service,sessions,clock);calendar.refresh()
    let screen=CalendarScreen(controller:calendar),window=NSWindow(contentRect:screen.bounds,styleMask:.borderless,backing:.buffered,defer:false)
    window.isReleasedWhenClosed=false;window.contentView=screen;screen.layoutSubtreeIfNeeded()
    try executionUIChecks(root,checks)
    try contextObstacleChecks(root,checks)
    try contextPanelChecks(root,checks)
    try editorSegmentChecks(checks)
    try editorRecoveryChecks(checks); try editorManualChecks(checks); try editorVisualChecks(root,checks)
    try adaptiveCalendarChecks(root,checks)
    try settingsChecks(root,checks)
    try videoFocusChecks(screen,window,checks);try modalChecks(screen,window,checks);try calendarWorkChecks(checks);try interactionChecks(screen,window,service,checks);try visualChecks(root,checks);try auxiliaryChecks(root,checks);try agendaIdentityChecks(root,checks);try timelineIdentityChecks(checks)
}catch{errorText=String(describing:error)}
let report:[String:Any]=["passed":errorText.isEmpty,"checks":checks.values,"error":errorText,
    "verification":["becameActive":app.isActive],"windowCountVisible":app.windows.filter(\.isVisible).count,
    "nativeAudio":["outputMuted":true],"services":"in-memory fixture; no EventKit or audio engine instantiated"]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty{fputs(errorText+"\n",stderr);exit(1)}

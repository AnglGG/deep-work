import Foundation
import AppKit
import PowerUI

let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
let root=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
var values:[[String:Any]]=[],errorText=""
func check(_ name:String,_ ok:Bool){values.append(["name":name,"passed":ok]);if !ok && errorText.isEmpty{errorText="failed: "+name}}
var picked:[KeepAwakeMode]=[]
let menu=KeepAwakeMenu{picked.append($0)}
menu.update(requested:.displayOff,decision:KeepAwakeDecision(effective:.displayOff))
check("one item per mode",menu.menu.items.count == 4)
check("check mark on the requested mode",menu.menu.items.filter{$0.state == .on}.map(\.title) == ["Pantalla apagada"])
menu.menu.performActionForItem(at:3)
check("choosing reports the mode",picked == [.lidClosed])
menu.update(requested:.lidClosed,decision:KeepAwakeDecision(effective:.displayOff,limit:.lidNeedsCharger))
check("a limit adds a disabled explanation",menu.menu.items.count == 6 && menu.menu.items.last?.title == "Tapa cerrada solo con cargador" && menu.menu.items.last?.isEnabled == false)
check("no limit, no text",KeepAwakeText.limit(.awake,KeepAwakeDecision(effective:.awake)) == nil)
check("lock failure is explained",KeepAwakeText.limit(.lidClosed,KeepAwakeDecision(effective:.lidClosed),lidFailure:"sin vigilante instalado") == "Tapa cerrada no disponible: sin vigilante instalado")
let report:[String:Any]=["passed":errorText.isEmpty,"checks":values,"error":errorText,
    "verification":["becameActive":app.isActive],"windowCountVisible":app.windows.filter(\.isVisible).count,
    "nativeAudio":["outputMuted":true],"services":"menu model only; no window, no system calls"]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty{fputs(errorText+"\n",stderr);exit(1)}

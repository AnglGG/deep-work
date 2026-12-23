import Foundation
import AppKit
import PowerUI

let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
let root=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
var values:[[String:Any]]=[],errorText=""
func check(_ name:String,_ ok:Bool){advanced();values.append(["name":name,"passed":ok]);if !ok && errorText.isEmpty{errorText="failed: "+name}}
check("durations: five always, «Este bloque» only with a block",KeepAwakeDuration.choices(blockRunning:false).map(\.label) == ["Sin límite","30 min","1 h","2 h","4 h"]
    && KeepAwakeDuration.choices(blockRunning:true).last == .block)
var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(identifier:"Europe/Madrid")!
let at=cal.date(from:DateComponents(year:2026,month:12,day:21,hour:15,minute:4))!
check("status off, endless, until a time and with the block",
    KeepAwakeText.status(on:false,duration:.indefinite,until:nil) == "Apagado · el Mac duerme como siempre"
    && KeepAwakeText.status(on:true,duration:.indefinite,until:nil) == "Activo · sin límite"
    && KeepAwakeText.status(on:true,duration:.minutes(60),until:at,calendar:cal) == "Activo · hasta las 15:04"
    && KeepAwakeText.status(on:true,duration:.block,until:nil) == "Activo · hasta que acabe el bloque")
check("the lid is part of on: a calm note with the charger",KeepAwakeText.note(on:true,decision:KeepAwakeDecision(effective:.awake)) == ("Puedes cerrar la tapa: seguirá trabajando.",false))
check("on battery the note says the lid sleeps it, without alarm",KeepAwakeText.note(on:true,decision:KeepAwakeDecision(effective:.awake,lidLock:false,limit:.lidNeedsCharger)).warning == false)
check("low battery and heat warn",KeepAwakeText.note(on:true,decision:KeepAwakeDecision(effective:.off,limit:.lowBattery)).warning
    && KeepAwakeText.note(on:true,decision:KeepAwakeDecision(effective:.awake,lidLock:false,limit:.hot)).warning)
check("lock failure is explained",KeepAwakeText.note(on:true,decision:KeepAwakeDecision(effective:.displayOff),lidFailure:"sin vigilante instalado").text == "La tapa cerrada no está disponible: sin vigilante instalado")
let report:[String:Any]=["passed":errorText.isEmpty,"checks":values,"error":errorText,
    "verification":["becameActive":app.isActive],"windowCountVisible":app.windows.filter(\.isVisible).count,
    "nativeAudio":["outputMuted":true],"services":"texts only; no window, no system calls"]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty{fputs(errorText+"\n",stderr);exit(1)}

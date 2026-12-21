import Foundation
import AppKit
import PowerDomain

let app=NSApplication.shared;app.setActivationPolicy(.prohibited)
let root=URL(fileURLWithPath:CommandLine.arguments[1]);try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
var values:[[String:Any]]=[],errorText=""
func check(_ name:String,_ ok:Bool){values.append(["name":name,"passed":ok]);if !ok && errorText.isEmpty{errorText="failed: "+name}}
let policy=KeepAwakePolicy()
func cond(_ ac:Bool,_ pct:Int?,_ t:ThermalLevel = .nominal)->PowerConditions{PowerConditions(onCharger:ac,batteryPercent:pct,thermal:t)}
func d(_ m:KeepAwakeMode,_ c:PowerConditions,_ p:KeepAwakePolicy=policy)->KeepAwakeDecision{KeepAwakeRules.decide(m,c,p)}

check("off holds nothing",d(.off,cond(true,90)) == KeepAwakeDecision(effective:.off))
check("off never takes the lid lock",!d(.off,cond(true,90)).lidLock && d(.off,cond(true,90)).assertion == nil)
check("awake prevents display sleep",d(.awake,cond(true,90)).assertion == .preventDisplaySleep && !d(.awake,cond(true,90)).lidLock)
check("display off prevents only system sleep",d(.displayOff,cond(false,80)).assertion == .preventSystemSleep && !d(.displayOff,cond(false,80)).lidLock)
check("lid closed on charger takes the lock and the system assertion",d(.lidClosed,cond(true,50)) == KeepAwakeDecision(effective:.lidClosed) && d(.lidClosed,cond(true,50)).lidLock && d(.lidClosed,cond(true,50)).assertion == .preventSystemSleep)
check("lid closed on battery needs permission",d(.lidClosed,cond(false,90)) == KeepAwakeDecision(effective:.displayOff,limit:.lidNeedsCharger))
check("lid closed on battery when allowed",d(.lidClosed,cond(false,90),KeepAwakePolicy(minimumBattery:20,lidClosedOnBattery:true)).lidLock)
check("low battery ends every mode",KeepAwakeMode.allCases.dropFirst().allSatisfy{d($0,cond(false,19)) == KeepAwakeDecision(effective:.off,limit:.lowBattery)})
check("minimum battery is inclusive",d(.awake,cond(false,20)).effective == .awake)
check("battery level is ignored on the charger",d(.lidClosed,cond(true,3)).lidLock)
check("desktop Mac without battery (always on AC)",d(.lidClosed,cond(true,nil)).lidLock)
check("unknown battery level off the charger fails closed",!d(.lidClosed,cond(false,nil)).lidLock)
check("hot drops the lid lock but keeps the system awake",d(.lidClosed,cond(true,90,.serious)) == KeepAwakeDecision(effective:.displayOff,limit:.hot))
check("hot keeps awake modes",d(.awake,cond(true,90,.serious)).effective == .awake)
check("critical heat ends every mode",KeepAwakeMode.allCases.dropFirst().allSatisfy{d($0,cond(true,90,.critical)) == KeepAwakeDecision(effective:.off,limit:.critical)})
check("policy clamps the minimum",KeepAwakePolicy(minimumBattery:150).minimumBattery == 100 && KeepAwakePolicy(minimumBattery:-3).minimumBattery == 0)
check("limits never raise the mode",KeepAwakeMode.allCases.allSatisfy{m in [cond(true,90),cond(false,5),cond(false,60,.serious),cond(true,90,.critical)].allSatisfy{c in
    let order:[KeepAwakeMode]=[.off,.awake,.displayOff,.lidClosed];return order.firstIndex(of:d(m,c).effective)! <= order.firstIndex(of:m)!}})
check("protocol lines end in newline",[LidLockProtocol.lock,LidLockProtocol.recover,LidLockProtocol.ok].allSatisfy{$0.hasSuffix("\n")})

let report:[String:Any]=["passed":errorText.isEmpty,"checks":values,"error":errorText,
    "verification":["becameActive":app.isActive],"windowCountVisible":app.windows.filter(\.isVisible).count,
    "nativeAudio":["outputMuted":true],"services":"pure rules; no IOKit, sockets or timers"]
try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:root.appendingPathComponent("native-module.json"))
if !errorText.isEmpty{fputs(errorText+"\n",stderr);exit(1)}

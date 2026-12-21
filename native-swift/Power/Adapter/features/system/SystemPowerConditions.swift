import Foundation
import IOKit.ps
import notify

/// Power source, battery and thermal state, delivered only by system notifications while observed:
/// notify(3) keys of IOPS (source change always; percent change only on battery) and
/// ProcessInfo.thermalStateDidChangeNotification. No timer, no polling; nothing registered while stopped.
final class SystemPowerConditions:PowerConditionsSource{
    private var tokens:[Int32]=[]
    private var percentToken:Int32?
    private var batteryTokens:[Int32]=[]
    private var last:PowerConditions?
    private var thermalObserver:NSObjectProtocol?
    private var onChange:((PowerConditions)->Void)?

    func start(_ onChange:@escaping (PowerConditions)->Void)->PowerConditions{
        stop()
        self.onChange=onChange
        var token:Int32=0
        if notify_register_dispatch(kIOPSNotifyPowerSource,&token,.main,{[weak self]_ in self?.changed()}) == NOTIFY_STATUS_OK{tokens.append(token)}
        thermalObserver=NotificationCenter.default.addObserver(forName:ProcessInfo.thermalStateDidChangeNotification,object:nil,queue:.main){[weak self]_ in self?.changed()}
        let now=Self.read(previous:nil)
        last=now
        follow(now)
        return now
    }

    func stop(){
        for token in tokens{notify_cancel(token)}
        tokens=[]
        if let percentToken{notify_cancel(percentToken)};percentToken=nil
        for token in batteryTokens{notify_cancel(token)};batteryTokens=[]
        watchingBattery=false
        last=nil
        if let attachToken{notify_cancel(attachToken)};attachToken=nil
        if let thermalObserver{NotificationCenter.default.removeObserver(thermalObserver)};thermalObserver=nil
        onChange=nil
    }

    deinit{stop()}

    private func changed(){
        guard let onChange else{return}
        let now=Self.read(previous:last)
        last=now
        follow(now)
        onChange(now)
    }

    /// Percent changes only matter on battery (the minimum applies there): on the charger, zero wakes.
    /// The public low-battery key backs up the private percent key on battery; while no battery is
    /// visible yet (early login), the attach key says when it appears.
    private func follow(_ now:PowerConditions){
        let wantPercent = !now.onCharger && now.batteryPercent != nil
        if wantPercent,!watchingBattery{
            watchingBattery=true
            percentToken=register(Self.percentChange)
            if let low=register(kIOPSNotifyLowBattery){batteryTokens.append(low)}
        }else if !wantPercent,watchingBattery{
            watchingBattery=false
            if let token=percentToken{notify_cancel(token)};percentToken=nil
            for token in batteryTokens{notify_cancel(token)};batteryTokens=[]
        }
        if now.batteryPercent == nil,attachToken == nil{attachToken=register(kIOPSNotifyAttach)}
        else if now.batteryPercent != nil,let token=attachToken{notify_cancel(token);attachToken=nil}
    }
    private var attachToken:Int32?
    private var watchingBattery=false

    private func register(_ name:String)->Int32?{
        var token:Int32=0
        return notify_register_dispatch(name,&token,.main,{[weak self]_ in self?.changed()}) == NOTIFY_STATUS_OK ? token : nil
    }

    /// IOPS posts this notify(3) key on every battery percent change (not declared in the public headers).
    static let percentChange="com.apple.system.powersources.percent"

    /// Fails closed: when IOPS cannot say what powers the Mac (early login, powerd restarting), it keeps
    /// the previous reading, or assumes battery, so lid-closed never starts on a guess.
    static func read(previous:PowerConditions?)->PowerConditions{
        var onCharger=previous?.onCharger ?? false,percent=previous?.batteryPercent
        if let info=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(){
            if let type=IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue(){onCharger=(type as String) == kIOPSACPowerValue}
            let list=(IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef])
            if list != nil{percent=nil} // an unreadable list keeps the previous level
            for source in list ?? []{
                guard let description=IOPSGetPowerSourceDescription(info,source)?.takeUnretainedValue() as? [String:Any],
                      (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                      let current=description[kIOPSCurrentCapacityKey] as? Int,let maximum=description[kIOPSMaxCapacityKey] as? Int,maximum>0 else{continue}
                percent=Int((Double(current)/Double(maximum)*100).rounded())
            }
        }
        let thermal:ThermalLevel
        switch ProcessInfo.processInfo.thermalState{
        case .nominal:thermal = .nominal
        case .fair:thermal = .fair
        case .serious:thermal = .serious
        default:thermal = .critical
        }
        return PowerConditions(onCharger:onCharger,batteryPercent:percent,thermal:thermal)
    }
}

import Foundation

/// What the person asked for. Both "on" modes keep the Mac working with the lid closed too (on battery too, down to the minimum).
public enum KeepAwakeMode:String,CaseIterable,Codable,Sendable{
    /// The Mac sleeps as usual.
    case off
    /// Screen and system stay on; closing the lid keeps it working.
    case awake
    /// The screen may turn off; the system keeps running (downloads, ssh, builds), lid closed included.
    case displayOff
}

/// The power assertion the adapter holds; macOS releases it when the process dies.
public enum KeepAwakeAssertion:String,Equatable,Sendable{
    case preventDisplaySleep
    case preventSystemSleep
}

public enum ThermalLevel:Int,Comparable,Sendable{
    case nominal,fair,serious,critical
    public static func <(a:Self,b:Self)->Bool{a.rawValue<b.rawValue}
}

/// System facts delivered by notifications (power source, battery, thermal state); never polled.
public struct PowerConditions:Equatable,Sendable{
    public var onCharger:Bool
    /// nil on a Mac without battery.
    public var batteryPercent:Int?
    public var thermal:ThermalLevel
    public init(onCharger:Bool,batteryPercent:Int?,thermal:ThermalLevel){
        self.onCharger=onCharger;self.batteryPercent=batteryPercent;self.thermal=thermal
    }
}

/// The person's limits. Ángel wants the lid closed to work on battery too (30/12/2026); below the minimum the Mac sleeps.
public struct KeepAwakePolicy:Equatable,Codable,Sendable{
    /// On battery, every mode ends below this percentage.
    public var minimumBattery:Int
    /// False: closing the lid on battery sleeps the Mac.
    public var lidClosedOnBattery:Bool
    public init(minimumBattery:Int=20,lidClosedOnBattery:Bool=true){
        self.minimumBattery=max(0,min(100,minimumBattery));self.lidClosedOnBattery=lidClosedOnBattery
    }
}

public enum KeepAwakeLimit:String,Equatable,Sendable{
    case lowBattery
    case lidNeedsCharger
    case hot
    case critical
}

/// What the adapter must hold right now, and why it holds less than asked.
public struct KeepAwakeDecision:Equatable,Sendable{
    public var effective:KeepAwakeMode
    public var assertion:KeepAwakeAssertion?
    /// Global SleepDisabled through the watcher's dead-man lock: what lets the lid close without sleeping.
    public var lidLock:Bool
    public var limit:KeepAwakeLimit?
    public init(effective:KeepAwakeMode,lidLock:Bool?=nil,limit:KeepAwakeLimit?=nil){
        self.effective=effective;self.limit=limit;self.lidLock=lidLock ?? (effective != .off)
        switch effective{
        case .off:assertion=nil
        case .awake:assertion = .preventDisplaySleep
        case .displayOff:assertion = .preventSystemSleep
        }
    }
}

public enum KeepAwakeRules{
    /// Pure: requested mode + conditions + policy -> what to hold. Safety limits only ever take things away.
    public static func decide(_ requested:KeepAwakeMode,_ conditions:PowerConditions,_ policy:KeepAwakePolicy)->KeepAwakeDecision{
        if requested == .off{return KeepAwakeDecision(effective:.off)}
        if conditions.thermal == .critical{return KeepAwakeDecision(effective:.off,limit:.critical)}
        if !conditions.onCharger,let percent=conditions.batteryPercent,percent<policy.minimumBattery{
            return KeepAwakeDecision(effective:.off,limit:.lowBattery)
        }
        // A closed lid traps heat: without the lock, closing the lid sleeps the Mac as usual.
        if conditions.thermal >= .serious{return KeepAwakeDecision(effective:requested,lidLock:false,limit:.hot)}
        // An unreadable battery level cannot honour the minimum, so the lid is not locked on a guess.
        if !conditions.onCharger,!policy.lidClosedOnBattery || conditions.batteryPercent == nil{
            return KeepAwakeDecision(effective:requested,lidLock:false,limit:.lidNeedsCharger)
        }
        return KeepAwakeDecision(effective:requested)
    }
}

/// Wire protocol with deepwork-power-watcher (native-swift/Power/Adapter/watcher/power-watcher.c).
public enum LidLockProtocol{
    public static let lock="lock\n"
    public static let recover="recover\n"
    public static let ok="ok\n"
    public static let launchdLabel="local.angel.deepwork.power-watcher"
    public static let socketName="power-watcher.sock"
}

import Foundation

/// What the person asked for. Each mode includes the previous one.
public enum KeepAwakeMode:String,CaseIterable,Codable,Sendable{
    /// The Mac sleeps as usual.
    case off
    /// Screen and system stay on.
    case awake
    /// The screen may turn off; the system keeps running (downloads, ssh, builds).
    case displayOff
    /// The system keeps running with the lid closed (global SleepDisabled, held by a dead-man lock).
    case lidClosed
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

/// The person's limits. Defaults are placeholders until Ángel decides them.
public struct KeepAwakePolicy:Equatable,Codable,Sendable{
    /// On battery, every mode ends below this percentage.
    public var minimumBattery:Int
    /// Lid closed on battery is only allowed when true.
    public var lidClosedOnBattery:Bool
    public init(minimumBattery:Int=20,lidClosedOnBattery:Bool=false){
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
    public var lidLock:Bool
    public var limit:KeepAwakeLimit?
    public init(effective:KeepAwakeMode,limit:KeepAwakeLimit?=nil){
        self.effective=effective;self.limit=limit;lidLock=effective == .lidClosed
        switch effective{
        case .off:assertion=nil
        case .awake:assertion = .preventDisplaySleep
        case .displayOff,.lidClosed:assertion = .preventSystemSleep
        }
    }
}

public enum KeepAwakeRules{
    /// Pure: requested mode + conditions + policy -> what to hold. Safety limits only ever lower the mode.
    public static func decide(_ requested:KeepAwakeMode,_ conditions:PowerConditions,_ policy:KeepAwakePolicy)->KeepAwakeDecision{
        if requested == .off{return KeepAwakeDecision(effective:.off)}
        if conditions.thermal == .critical{return KeepAwakeDecision(effective:.off,limit:.critical)}
        if !conditions.onCharger,let percent=conditions.batteryPercent,percent<policy.minimumBattery{
            return KeepAwakeDecision(effective:.off,limit:.lowBattery)
        }
        guard requested == .lidClosed else{return KeepAwakeDecision(effective:requested)}
        // A closed lid traps heat: drop to display-off (lid closing then sleeps the Mac) when hot.
        if conditions.thermal >= .serious{return KeepAwakeDecision(effective:.displayOff,limit:.hot)}
        if !conditions.onCharger,!policy.lidClosedOnBattery{ // battery level unknown counts as battery
            return KeepAwakeDecision(effective:.displayOff,limit:.lidNeedsCharger)
        }
        return KeepAwakeDecision(effective:.lidClosed)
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

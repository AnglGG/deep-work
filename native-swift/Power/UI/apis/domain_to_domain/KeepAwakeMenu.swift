import AppKit

/// Words for the keep-awake switch, shared by any placement (notch, menu bar, settings).
public enum KeepAwakeText{
    public static func title(_ mode:KeepAwakeMode)->String{
        switch mode{
        case .off:"Dormir con normalidad"
        case .awake:"Despierto"
        case .displayOff:"Pantalla apagada"
        case .lidClosed:"Tapa cerrada"
        }
    }
    public static func detail(_ mode:KeepAwakeMode)->String{
        switch mode{
        case .off:"El Mac duerme como siempre"
        case .awake:"Ni la pantalla ni el Mac se duermen"
        case .displayOff:"La pantalla se apaga; el Mac sigue trabajando"
        case .lidClosed:"Sigue trabajando con la tapa cerrada"
        }
    }
    /// nil when the requested mode is in effect.
    public static func limit(_ requested:KeepAwakeMode,_ decision:KeepAwakeDecision,lidFailure:String?=nil)->String?{
        if let lidFailure,decision.lidLock{return "Tapa cerrada no disponible: "+lidFailure}
        switch decision.limit{
        case nil:return nil
        case .lowBattery?:return "Batería baja: el Mac vuelve a dormir"
        case .lidNeedsCharger?:return "Tapa cerrada solo con cargador"
        case .hot?:return "Temperatura alta: tapa cerrada en pausa"
        case .critical?:return "Temperatura crítica: el Mac vuelve a dormir"
        }
    }
}

/// The switch as a menu: one item per mode with a check mark on the requested one and, when a safety
/// limit applies, a disabled line saying why. Rebuilt on demand; it owns no state and no timer.
public final class KeepAwakeMenu:NSObject{
    public let menu=NSMenu(title:"Mantener despierto")
    private let choose:(KeepAwakeMode)->Void

    public init(choose:@escaping (KeepAwakeMode)->Void){self.choose=choose;super.init()}

    public func update(requested:KeepAwakeMode,decision:KeepAwakeDecision,lidFailure:String?=nil){
        menu.removeAllItems()
        for mode in KeepAwakeMode.allCases{
            let item=NSMenuItem(title:KeepAwakeText.title(mode),action:#selector(picked(_:)),keyEquivalent:"")
            item.target=self;item.representedObject=mode.rawValue
            item.toolTip=KeepAwakeText.detail(mode)
            item.state=mode == requested ? .on : .off
            menu.addItem(item)
        }
        if let text=KeepAwakeText.limit(requested,decision,lidFailure:lidFailure){
            menu.addItem(.separator())
            let note=NSMenuItem(title:text,action:nil,keyEquivalent:"");note.isEnabled=false
            menu.addItem(note)
        }
    }

    @objc private func picked(_ item:NSMenuItem){
        guard let raw=item.representedObject as? String,let mode=KeepAwakeMode(rawValue:raw) else{return}
        choose(mode)
    }
}

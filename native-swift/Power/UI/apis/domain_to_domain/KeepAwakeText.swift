import Foundation

/// How long «Mantener despierto» lasts once turned on. `block` ends with the focus block in progress.
public enum KeepAwakeDuration:Equatable,Sendable{
    case indefinite
    case minutes(Int)
    case block

    /// The choices the notch offers, in order; `block` only while a focus block runs.
    public static func choices(blockRunning:Bool)->[KeepAwakeDuration]{
        [.indefinite,.minutes(30),.minutes(60),.minutes(120),.minutes(240)]+(blockRunning ? [.block] : [])
    }
    public var label:String{
        switch self{
        case .indefinite:"Sin límite"
        case .block:"Este bloque"
        case .minutes(let m):m<60 ? "\(m) min" : "\(m/60) h"
        }
    }
}

/// What the switch's lines say. Plain words, no jargon: the lid is part of «on», never a separate mode.
public enum KeepAwakeText{
    public static let title="Mantener despierto"
    public static let displaySleeps="Dejar que la pantalla se apague"

    /// Under the title: «Apagado…», «Activo · sin límite», «Activo · hasta las 15:40», «Activo · hasta que acabe el bloque».
    public static func status(on:Bool,duration:KeepAwakeDuration,until:Date?,calendar:Calendar = .current)->String{
        guard on else{return "Apagado · el Mac duerme como siempre"}
        switch duration{
        case .indefinite:return "Activo · sin límite"
        case .block:return "Activo · hasta que acabe el bloque"
        case .minutes:
            guard let until else{return "Activo"}
            let c=calendar.dateComponents([.hour,.minute],from:until)
            return String(format:"Activo · hasta las %d:%02d",c.hour ?? 0,c.minute ?? 0)
        }
    }

    /// The last line: what happens with the lid, or why the Mac is back to sleeping. `warning` draws it in the warning colour.
    public static func note(on:Bool,decision:KeepAwakeDecision,lidFailure:String?=nil)->(text:String,warning:Bool){
        guard on else{return ("Incluye la tapa cerrada con el cargador conectado.",false)}
        if let lidFailure,decision.lidLock{return ("La tapa cerrada no está disponible: "+lidFailure,true)}
        switch decision.limit{
        case nil:return ("Puedes cerrar la tapa: seguirá trabajando.",false)
        case .lidNeedsCharger?:return ("Sin cargador: si cierras la tapa, el Mac se dormirá.",false)
        case .hot?:return ("Temperatura alta: si cierras la tapa, el Mac se dormirá.",true)
        case .lowBattery?:return ("Batería baja: el Mac vuelve a dormir con normalidad.",true)
        case .critical?:return ("Temperatura crítica: el Mac vuelve a dormir con normalidad.",true)
        }
    }
}

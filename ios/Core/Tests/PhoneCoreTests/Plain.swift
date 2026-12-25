@testable import PhoneCore

extension Agenda {
    /// Without the dates that everybody knows, that are always there and have their own tests (`AheadTests`).
    var plain: Agenda {
        var a = self; if a.answers == nil { a.answers = Dictionary(uniqueKeysWithValues: ["san-valentin", "dia-del-padre", "dia-de-la-madre", "navidad", "reyes"].map { ($0, .never) }) }; return a
    }
}

import Foundation

/// When someone who is talking has finished. Nothing to press: a couple of seconds quiet and it is over.
public struct Listening: Equatable, Sendable {
    public enum State: Equatable, Sendable { case going, over, nothing }
    private var began: Date, word: Date?, loud: Date?, text = "", floor = 0.02
    public init(now: Date) { began = now }
    /// `level`: how loud the room is, 0 to 1. Words come a little after the voice, so the voice holds it open too, but not for long: with music on, it
    /// is over when no more words come.
    public mutating func hear(_ said: String, level: Double, now: Date) -> State {
        if said != text { text = said; word = now }
        if level > max(0.05, floor * 3) { loud = now }
        else { floor = floor * 0.9 + level * 0.1 } // The room's own noise, learnt while nobody speaks.
        guard let word else { return now.timeIntervalSince(began) > 7 ? .nothing : .going }
        let last = max(word, min(loud ?? word, word.addingTimeInterval(1.5)))
        return now.timeIntervalSince(last) >= 2 ? .over : .going
    }
}
/// What is said, as it would have been written: «a las diez» is «a las 10», and each sentence its line.
public enum Spoken {
    private static let hours = ["una", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve", "diez", "once", "doce"]
    public static func written(_ said: String) -> String {
        var text = said.replacing(#/(?<at>\ba las? )(?<hour>una|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce)\b/#.ignoresCase()) { found in
            "\(found.at)\((hours.firstIndex(of: found.hour.lowercased()) ?? 0) + 1)"
        }
        text = text.replacing(#/[.;?!]\s+(?=\p{Lu})/#, with: "\n")
        return text.split(separator: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .,;")) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

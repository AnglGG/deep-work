import Foundation

/// When someone who is talking has finished. Nothing to press: a couple of seconds quiet and it is over.
public struct Listening: Equatable, Sendable {
    public enum State: Equatable, Sendable { case going, over, nothing }
    private var began: Date, last: Date?, text = "", floor = 0.02
    public init(now: Date) { began = now }
    /// `level`: how loud the room is, 0 to 1. Words count more than noise: with music on, it also ends.
    public mutating func hear(_ said: String, level: Double, now: Date) -> State {
        if said != text { text = said; last = now }
        // The room's own noise, learnt while nobody speaks.
        else if level > max(0.05, floor * 3), let quiet = last, now.timeIntervalSince(quiet) < 1.2, !text.isEmpty { last = max(quiet, now.addingTimeInterval(-0.9)) }
        else { floor = floor * 0.9 + min(level, 0.2) * 0.1 }
        guard let last else { return now.timeIntervalSince(began) > 7 ? .nothing : .going }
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

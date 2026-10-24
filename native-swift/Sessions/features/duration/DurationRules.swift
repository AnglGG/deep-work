import Foundation

public enum DurationRules {
    public static func parse(_ raw: String) -> Int? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }),
              let value = Int(text), (1...1440).contains(value) else { return nil }
        return value
    }
    public static func step(_ value: Int, direction: Int, precise: Bool) -> Int {
        min(1440, max(1, value + direction * (precise ? 1 : 5)))
    }
    public static func drag(from minutes: Int, degrees: Double) -> Int {
        min(1440, max(5, Int(((Double(minutes) + degrees / 2) / 5).rounded()) * 5))
    }
    public static func clock(milliseconds: Double) -> String {
        let seconds = Int(ceil(max(0, milliseconds) / 1000))
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }
}

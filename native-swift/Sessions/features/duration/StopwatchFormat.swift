import Foundation

extension DurationRules {
    public static func stopwatch(milliseconds: Double) -> String {
        let seconds = Int(floor(max(0, milliseconds) / 1000))
        if seconds < 3600 { return "\(seconds / 60):" + String(format: "%02d", seconds % 60) }
        return "\(seconds / 3600):" + String(format: "%02d:%02d", seconds / 60 % 60, seconds % 60)
    }
}

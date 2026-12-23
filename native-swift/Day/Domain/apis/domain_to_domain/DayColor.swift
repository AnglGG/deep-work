import Foundation

/// An sRGB colour as plain numbers, so AppKit and SwiftUI build their own from it.
public struct DayRGB: Equatable, Sendable {
    public var red: Double, green: Double, blue: Double
    public init(red: Double, green: Double, blue: Double) { self.red = red; self.green = green; self.blue = blue }
    /// WCAG relative luminance.
    public var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
    /// Whether black text reads better than white on this colour (always at least 4.5:1).
    public var wantsBlackText: Bool { luminance > 0.179 }
    /// Mixed with white: `share` is how much of this colour stays (1 = all).
    public func mixedWithWhite(keeping share: Double) -> DayRGB {
        DayRGB(red: red * share + 1 - share, green: green * share + 1 - share, blue: blue * share + 1 - share)
    }
}

/// «El color es la hora»: worked time takes the sky's colour at that hour.
public enum DayColor {
    static let stops: [(hour: Double, red: Double, green: Double, blue: Double)] = [
        (8, 124, 172, 255), (10, 104, 194, 250), (11.7, 164, 220, 252), (12.6, 252, 236, 204), (14, 255, 214, 112),
        (16.5, 255, 177, 84), (18.5, 255, 138, 92), (20, 245, 104, 126), (21.3, 152, 76, 190), (22.7, 86, 76, 196), (24, 56, 58, 156),
    ]
    /// The colour at an hour of the day (11.7 = 11:42). Before 8:00 it stays as at 8:00; past 24 as at 24.
    public static func at(hour: Double) -> DayRGB {
        let h = min(24, max(8, hour))
        let next = stops.firstIndex { $0.hour >= h } ?? stops.count - 1
        let b = stops[max(1, next)], a = stops[max(1, next) - 1], share = (h - a.hour) / (b.hour - a.hour)
        func mix(_ x: Double, _ y: Double) -> Double { (x + (y - x) * share) / 255 }
        return DayRGB(red: mix(a.red, b.red), green: mix(a.green, b.green), blue: mix(a.blue, b.blue))
    }
    public static func hour(of date: Date, calendar: Calendar) -> Double {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60 + Double(c.second ?? 0) / 3600
    }
    public static func at(_ date: Date, calendar: Calendar) -> DayRGB { at(hour: hour(of: date, calendar: calendar)) }
    /// Evenly spaced colours from one hour to another, for a gradient from top to bottom.
    public static func gradient(from: Double, to: Double, steps: Int = 7) -> [DayRGB] {
        let n = max(2, steps); return (0..<n).map { at(hour: from + (to - from) * Double($0) / Double(n - 1)) }
    }
    /// The title of a planned block on black: its hour's colour, lightened at night so it still reads.
    public static func title(hour: Double) -> DayRGB { hour >= 20 ? at(hour: hour).mixedWithWhite(keeping: 0.58) : at(hour: hour) }
}

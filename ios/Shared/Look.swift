import SwiftUI
import DayDomain
import PhoneCore

extension Color {
    init(_ c: DayRGB) { self.init(.sRGB, red: c.red, green: c.green, blue: c.blue) }
    init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    static let ink = Color(hex: 0xF5F5F7), second = Color(hex: 0x98989D), quiet = Color(hex: 0x8E8E93), surface = Color(hex: 0x1C1C1E)
    static let bar = Color(hex: 0x232326), control = Color(hex: 0x2C2C2F), amber = Color(hex: 0xFFB158), late = Color(hex: 0xFF8A6B)
    /// Where a task stands, as on the Mac: «Siguiente», «En curso» and «Más tarde».
    static let next = Color(hex: 0x68C2FA), doing = Color(hex: 0xFFB154), later = Color(hex: 0xB39AF5)
    static func hour(_ h: Double) -> Color { Color(DayColor.at(hour: h)) }
    /// Text over the colour of an hour.
    static func over(_ h: Double, dim: Double = 1) -> Color { let c = DayColor.at(hour: h); return DayRGB(red: c.red * dim, green: c.green * dim, blue: c.blue * dim).wantsBlackText ? .black : .white }
}
extension LinearGradient {
    static func sky(_ from: Double, _ to: Double, _ start: UnitPoint = .top, _ end: UnitPoint = .bottom) -> LinearGradient {
        LinearGradient(colors: DayColor.gradient(from: from, to: to).map { Color($0) }, startPoint: start, endPoint: end)
    }
}
extension Date {
    var hour: Double { DayColor.hour(of: self, calendar: Place.calendar) }
    var clock: String { Spanish.clock(self, Place.calendar) }
}

/// The circle that completes, the one of Reminders. Its size is the font's.
struct Check: View {
    var on: Bool, ring: Color = .secondary, fill: Color = .hour(11)
    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").fontWeight(on ? .regular : .light).foregroundStyle(on ? fill : ring).contentTransition(.symbolEffect(.replace))
    }
}

extension Color {
    /// The colour of its hour, light enough to be read; orange with only a day.
    static func tone(_ one: Jotted) -> Color { one.hour.map { Color(DayColor.title(hour: $0)) } ?? (one.place.isEmpty ? .quiet : .amber) }
}
/// The two shapes, small: the outline of a block, or the circle of a task.
struct Mark: View {
    var hour: Double?
    var color: Color
    var size: CGFloat
    var body: some View {
        Group {
            if hour != nil { RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).strokeBorder(color, lineWidth: 2).frame(width: size * 1.1, height: size * 0.76) }
            else { Circle().strokeBorder(color, lineWidth: 1.6).frame(width: size * 0.94, height: size * 0.94) }
        }.alignmentGuide(.firstTextBaseline) { $0[.bottom] + (hour == nil ? -1 : -2) }.accessibilityHidden(true)
    }
}

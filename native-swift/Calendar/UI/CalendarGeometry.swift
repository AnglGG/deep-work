import AppKit

enum CalendarGeometry {
    static let hour: CGFloat = 64
    static let gutter: CGFloat = 42
    static let maximumDayWidth: CGFloat = 1000
}
extension CalendarScreen {
    var gridWidth: CGFloat { min(bounds.width - 64, controller.week ? bounds.width - 64 : CalendarGeometry.maximumDayWidth) }
    var gridLeft: CGFloat { (bounds.width - gridWidth) / 2 }
    var titleY: CGFloat { bounds.height < 580 ? 66 : 72 }
    var headerRows: CGFloat { bounds.width < 480 ? 28 : 0 }
}

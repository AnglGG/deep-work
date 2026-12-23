import PhoneCore
import SwiftUI

/// The system's springs. With «Reducir movimiento» there are none.
@MainActor enum Move {
    private static func unless(_ a: Animation) -> Animation? { UIAccessibility.isReduceMotionEnabled ? nil : a }
    static var smooth: Animation? { unless(.smooth) }
    static var entry: Animation? { unless(.bouncy) }
    static var quick: Animation? { unless(.snappy(duration: 0.25)) }
}

/// The agenda could not be read. The file stays as it was, so no empty day is shown nor written.
struct UnreadView: View {
    let retry: () -> Void
    var body: some View {
        ContentUnavailableView {
            Label("No se han podido leer tus datos", systemImage: "exclamationmark.triangle")
        } description: { Text("Siguen en el iPhone, no se ha cambiado nada.") } actions: { Button("Probar otra vez", action: retry).buttonStyle(.bordered) }
            .background(.black)
    }
}

/// The system's row, except with very large text: there it sends the second line of a title under the icon.
struct RowLabel: LabelStyle {
    @Environment(\.dynamicTypeSize) private var type
    func makeBody(configuration: Configuration) -> some View {
        if type.isAccessibilitySize { HStack(alignment: .firstTextBaseline, spacing: 12) { configuration.icon.accessibilityHidden(true); configuration.title.multilineTextAlignment(.leading) } } else { Label(configuration) }
    }
}

/// Four moments and no more: pick up, fit, complete, close.
@MainActor enum Haptic {
    private static let medium = UIImpactFeedbackGenerator(style: .medium), soft = UIImpactFeedbackGenerator(style: .soft), rigid = UIImpactFeedbackGenerator(style: .rigid), notice = UINotificationFeedbackGenerator()
    static func pick(light: Bool = false) { light ? soft.impactOccurred(intensity: 0.6) : medium.impactOccurred() }
    static func settle() { rigid.impactOccurred(intensity: 0.8) }
    static func complete() { rigid.impactOccurred(intensity: 0.6) }
    static func close() { notice.notificationOccurred(.success) }
}

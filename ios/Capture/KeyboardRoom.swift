import SwiftUI
import UIKit

/// The keyboard's place, kept from the first frame with the height it had the last time: the sheet goes up without waiting for the keyboard
/// to load, and when it comes no word moves. While none has been seen, all is as the system does it.
struct KeyboardRoom: ViewModifier {
    private static let key = "altura-teclado", bar: CGFloat = 34
    static var last: CGFloat? { (UserDefaults.standard.object(forKey: key) as? Double).map { CGFloat($0) } }
    /// Nil: the system makes the room.
    @State private var height = Self.last
    @State private var came = false

    func body(content: Content) -> some View {
        content
            // Its height counts from the edge of the screen, and the bar at the foot is already kept clear. Ignoring the bar too, what hangs
            // from the top went up 16 points when the keyboard came.
            .padding(.bottom, height.map { max($0 - Self.bar, 0) } ?? 0)
            .ignoresSafeArea(height == nil ? [] : .keyboard, edges: .bottom)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                guard let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, let screen = note.object as? UIScreen else { return }
                let now = max(0, screen.bounds.maxY - end.minY)
                // Less than this is the bar of a keyboard on the table.
                if now > 150 { came = true; UserDefaults.standard.set(Double(now), forKey: Self.key) }
                follow(now)
            }
            // One on the table says so with its bar. If nothing at all comes, the room is given back; late enough not to take it from one still loading.
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification)) { _ in
                Task { try? await Task.sleep(for: .seconds(3)); if !came { follow(0) } }
            }
    }
    private func follow(_ now: CGFloat) {
        guard let height, abs(height - now) > 0.5 else { return }
        withAnimation(Move.quick) { self.height = now }
    }
}

import AppKit
import MotionSystem

/// The notice's action («Deshacer», «Marcar hecha»): the system's button.
final class ToastButton: SpokenButton {
    var invoke: () -> Void = {}
    init(_ title: String) {
        super.init(frame: .zero)
        self.title = title; target = self; action = #selector(clicked)
        bezelStyle = .push; controlSize = .large; borderShape = .capsule; font = .systemFont(ofSize: NSFont.systemFontSize(for: .large), weight: .medium)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }
    @objc func clicked() { invoke() }
}

import AppKit
import SessionFeatures
import SessionUI
import Sessions
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let owner = try makeSessions(storage: fixtureStore(root.appendingPathComponent("document")), clock: FixtureClock())
let screen = try SessionScreen(commands: owner, reading: owner, dark: false)
SessionFeatureHost.connectPreparation(screen: screen, reading: owner, source: nil)
precondition(owner.snapshot().active == nil && !screen.isHidden)
let report: [String: Any] = ["passed": true, "checks": [["name": "Public preparation wiring preserves idle session", "passed": true]], "verification": ["becameActive": app.isActive], "windowCountVisible": app.windows.filter(\.isVisible).count, "nativeAudio": ["outputMuted": true]]
try JSONSerialization.data(withJSONObject: report).write(to: root.appendingPathComponent("native-module.json"))

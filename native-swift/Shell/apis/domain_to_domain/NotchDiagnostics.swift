import Foundation

/// Non-content status for diagnosing presentation without controlling another application.
public struct NotchDiagnostics: Codable {
    public let enabled: Bool, shouldShow: Bool, panelExists: Bool, visible: Bool, onActiveSpace: Bool
    public let applicationHidden: Bool, updates: Int, presentAttempts: Int
    public let phase: String
    public let alpha: Double?
    public let lastUpdate: Date?
    public init(enabled: Bool, shouldShow: Bool, panelExists: Bool, visible: Bool, onActiveSpace: Bool,
                applicationHidden: Bool, updates: Int, presentAttempts: Int, phase: String, alpha: Double?, lastUpdate: Date?) {
        self.enabled = enabled; self.shouldShow = shouldShow; self.panelExists = panelExists; self.visible = visible
        self.onActiveSpace = onActiveSpace; self.applicationHidden = applicationHidden; self.updates = updates
        self.presentAttempts = presentAttempts; self.phase = phase; self.alpha = alpha; self.lastUpdate = lastUpdate
    }
}

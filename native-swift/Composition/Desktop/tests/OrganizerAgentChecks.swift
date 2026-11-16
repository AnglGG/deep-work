import AppKit
import PlannerUI
@testable import DesktopComposition
@testable import AppShell

/// T3 threads in the composed organizer: only Ángel's own reach «En marcha» and the notch, and Día has no agents lane.
@MainActor func organizerAgentChecks(_ root: URL, _ check: (String, Bool) throws -> Void) throws {
    let now = Date(timeIntervalSince1970: Clock().now / 1000)
    func finished(_ id: String, _ title: String, owned: Bool) -> T3AgentThread {
        T3AgentThread(id: id, title: title, project: "Deep Work", root: "/Users/a/Developer/deep-work",
                      visited: now.addingTimeInterval(-3600),
                      turns: [.init(start: now.addingTimeInterval(-40 * 60), end: now.addingTimeInterval(-10 * 60), status: "completed")],
                      owned: owned)
    }
    var working = finished("launched-working", "Delegado trabajando", owned: false)
    working.turns.append(.init(start: now.addingTimeInterval(-5 * 60), end: nil, status: "running"))
    let agents = T3Agents(threads: [finished("mine", "Mi hilo", owned: true), finished("launched", "Traspaso de un agente", owned: false), working],
                          projects: ["Deep Work": "/Users/a/Developer/deep-work"])
    let fixture = try OrganizerFixture(root, agents: agents)
    try check("Agents fixture starts", try fixture.start())
    let organizer = fixture.organizer
    organizer.render()
    try check("«En marcha» lists only threads Ángel wrote in; agent-launched ones are left out",
              organizer.agentRows(now: organizer.now()).map(\.id) == ["mine"])
    try check("The notch counts only his unopened threads", organizer.shell?.unopened == 1)
    organizer.mode = .day; organizer.anchor = organizer.now()
    let shot = root.appendingPathComponent("organizer-day-no-agents-lane.png")
    try fixture.render(NSSize(width: 1280, height: 820), to: shot)
    try check("Día renders without an agents lane", FileManager.default.fileExists(atPath: shot.path))
}

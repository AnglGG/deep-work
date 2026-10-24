import Sessions

// Simulates the synchronous ShellSessionOutput callback of a composition adapter.
final class PublishingCommands: SessionCommands {
    let owner: any SessionCommands
    var published: () -> Void = {}
    init(_ owner: any SessionCommands) { self.owner = owner }
    func configure(_ value: SessionConfiguration) throws { try owner.configure(value); published() }
    func start(objective: String) throws { try owner.start(objective: objective); published() }
    func pause() throws { try owner.pause(); published() }
    func resume() throws { try owner.resume(); published() }
    func finish() throws { try owner.finish(); published() }
    func checkpoint() throws { try owner.checkpoint(); published() }
    func tick() throws { try owner.tick(); published() }
}

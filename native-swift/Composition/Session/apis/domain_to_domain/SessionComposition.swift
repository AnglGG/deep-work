import Foundation
import Sessions
import Contracts
import SessionUI

// One composition = one state writer. Legacy is never connected to this archive.
public final class SessionComposition: SessionCommands, SessionCompletionCommands {
    public let sessions: any SessionsReading
    public private(set) var screen: SessionScreen!
    public var audioControl: any SessionAudioControl { owner }
    public var calendarMetadata: any SessionCalendarMetadata { owner }
    private let owner: any SessionsAPI
    private let sound: (SessionSoundIntent) -> Void
    private let shell: (ShellSessionStatus) -> Void
    public init(storage: SessionStorage, clock: SessionClock, dark: Bool, chrome: SessionChrome = .reference,
                sound: @escaping (SessionSoundIntent) -> Void = { _ in },
                shell: @escaping (ShellSessionStatus) -> Void = { _ in }) throws {
        owner = try makeSessions(storage: storage, clock: clock)
        sessions = owner
        self.sound = sound
        self.shell = shell
        screen = try SessionScreen(commands: self, reading: owner, dark: dark, chrome: chrome)
    }
    public func configure(_ value: SessionConfiguration) throws {
        try owner.configure(value)
        publish()
    }
    public func start(objective: String) throws {
        try owner.start(objective: objective)
        sound(.prepare)
        sound(.play)
        publish()
    }
    public func pause() throws {
        try owner.pause()
        sound(.pause)
        publish()
    }
    public func resume() throws {
        try owner.resume()
        if owner.snapshot().active?.audioPaused != true { sound(.play) }
        publish()
    }
    public func finish() throws {
        try owner.finish()
        sound(.finish)
        publish()
    }
    public func checkpoint() throws {
        try owner.checkpoint()
        publish()
    }
    public func tick() throws {
        let wasActive = owner.snapshot().active != nil
        try owner.tick()
        if wasActive && owner.snapshot().active == nil { sound(.finish) }
        publish()
    }
    public func extend(recordID: String, minutes: Int) throws {
        try owner.extend(recordID: recordID, minutes: minutes)
        publish()
        sound(.prepare)
        if owner.snapshot().active?.audioPaused != true { sound(.play) }
    }
    public func undoFinish(recordID: String) throws {
        try owner.undoFinish(recordID: recordID)
        publish()
    }
    public func updateNote(recordID: String, note: String) throws {
        try owner.updateNote(recordID: recordID, note: note)
        publish()
    }
    public func editActive(recordID: String, objective: String, kind: String, note: String) throws {
        try owner.editActive(recordID: recordID, objective: objective, kind: kind, note: note)
        publish()
    }
    private func publish() {
        let value = owner.snapshot()
        shell(ShellSessionStatus(phase: value.active?.phase ?? "ready",
            clock: DurationRules.clock(milliseconds: value.remainingMs), objective: value.active?.objective ?? ""))
        screen?.refresh()
    }
}

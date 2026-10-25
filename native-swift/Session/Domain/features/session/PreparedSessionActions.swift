import Foundation

extension ActiveSessions: SessionPreparedCommands, SessionLifecycleCommands {
    func startPrepared(_ plan: PreparedSession) throws {
        guard active == nil, (1...1440).contains(plan.minutes), ["deep", "shallow"].contains(plan.kind),
              Set(plan.metadata.values.keys).isSubset(of: CalendarSyncFields.keys)
        else { throw SessionFailure.invalidConfiguration }
        try transaction {
            let configuration = SessionConfiguration(minutes: plan.minutes, mode: "timer", kind: plan.kind)
            active = newRecord(configuration: configuration, objective: plan.objective)
            active?.calendarSync = plan.metadata
        }
    }
    func suspend() throws {
        guard active?.phase == "running" else { return }
        if snapshot().remainingMs == 0 { try finish() } else { try pause() }
    }
    func recoverReview() throws {
        if active?.phase == "review" { try finish() }
    }
}

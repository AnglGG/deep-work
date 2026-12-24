import Foundation

extension ActiveSessions: SessionPreparedCommands, SessionLifecycleCommands {
    func startPrepared(_ plan: PreparedSession) throws {
        guard active == nil, (1...1440).contains(plan.minutes), ["deep", "shallow"].contains(plan.kind),
              Set(plan.metadata.values.keys).isSubset(of: CalendarSyncFields.keys)
        else { throw SessionFailure.invalidConfiguration }
        guard plan.deadline.map({ $0.isFinite && $0 > clock.now && $0 <= clock.now + Double(plan.minutes * 60000) }) ?? true else { throw SessionFailure.invalidConfiguration }
        try transaction {
            let configuration = SessionConfiguration(minutes: plan.minutes, mode: "timer", kind: plan.kind)
            active = newRecord(configuration: configuration, objective: plan.objective)
            active?.calendarSync = plan.metadata
            active?.deadline = plan.deadline
            if let deadline = plan.deadline { active?.segments?[0].provisionalEnd = SessionTime.stamp(deadline) }
        }
    }
    func suspend() throws {
        guard active?.phase == "running" else { return }
        if snapshot().remainingMs == 0 { try finish() } else { try pause() }
    }
    var cutShort: Double? {
        // Gone on since, or paused by him, it has counted beyond that.
        guard let active, let cut, active.phase == "paused", active.id == cut.session, SessionTime.milliseconds(active.checkpointAt) == cut.at else { return nil }
        return cut.at
    }
    func recoverReview() throws {
        if active?.phase == "review" { try finish() }
    }
}

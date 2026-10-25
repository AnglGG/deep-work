import AppKit

/// Calendar supplies a fresh validated plan on each start attempt; no Calendar rules enter UI.
public protocol SessionPreparationSource: AnyObject {
    func revalidate() throws -> PreparedSession?
}
enum SessionPreparationFailure: Error { case unavailable }

extension SessionScreen {
    public var durationMinutes: Int { reading.snapshot().configuration.minutes }
    public var sessionMode: String { reading.snapshot().active?.mode ?? configuration.mode }
    public func selectDuration(minutes: Int) { configure(minutes: minutes) }
    public func selectMode(_ mode: String) { configure(mode: mode) }
    public func setAppearance(dark: Bool) { self.dark = dark; refresh() }
    public func connectPreparation(_ source: (any SessionPreparationSource)?, commands: (any SessionPreparedCommands)?) {
        preparationSource = source
        preparedCommands = commands
    }
    public func showPreparation(_ plan: PreparedSession?) {
        preparedPreview = plan
        refresh()
    }
    public func beginSession() {
        if !dial.editor.isHidden {
            guard let minutes = DurationRules.parse(dial.editor.stringValue) else {
                dial.finishEditing(restoreFocus: true)
                return
            }
            dial.endEditing()
            guard configure(minutes: minutes) else { return }
        }
        perform {
            if let source = preparationSource {
                guard let plan = try source.revalidate(), let preparedCommands else {
                    throw SessionPreparationFailure.unavailable
                }
                try preparedCommands.startPrepared(PreparedSession(minutes: plan.minutes, kind: plan.kind,
                    objective: objective.stringValue == preparedPreview?.objective ? plan.objective : objective.stringValue,
                    metadata: plan.metadata))
            } else { try commands.start(objective: objective.stringValue) }
            preparedPreview = nil
            completionID = nil
            completionExpires = nil
            note.isHidden = true
        }
    }
    func completeFromCurrentState() {
        objective.stringValue = ""
        completionID = reading.records().first?.id
        completionExpires = presentationNow().addingTimeInterval(8)
        message = "Guardado"
    }
}

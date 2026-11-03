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
        if preparationSource != nil, onPreparedStartConflict?(objective.stringValue) == true { return }
        perform {
            if let source = preparationSource {
                guard let plan = try source.revalidate(), let preparedCommands else {
                    throw SessionPreparationFailure.unavailable
                }
                try preparedCommands.startPrepared(PreparedSession(minutes: plan.minutes, kind: plan.kind,
                    objective: objective.stringValue == preparedPreview?.objective ? plan.objective : objective.stringValue,
                    metadata: plan.metadata, deadline: plan.deadline))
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
        if let record = reading.records().first, record.mode == "timer",
           record.elapsedMs >= record.targetMs || record.deadline.map({ $0 <= presentationNow().timeIntervalSince1970 * 1000 }) == true {
            extensionView.recordID = record.id
            extensionView.detail.stringValue = record.objective + "\nTrabajo guardado. El reloj está detenido."
            extensionView.warning.stringValue = ""; extensionView.confirmedWarning = ""
            extensionView.minutes.isHidden = true; extensionView.confirm.isHidden = true
            extensionView.isHidden = false
            window?.makeFirstResponder(extensionView.done)
        }
        message = "Guardado"
    }
}

import AppKit

extension SessionScreen {
    func add(_ key: String, _ title: String, _ action: @escaping () -> Void) {
        let button = SessionButton(title, action: action)
        button.textSize = ["pause", "finish"].contains(key) ? 13 : ["25", "50", "90"].contains(key) ? 12 : 11
        buttons[key] = button
        addSubview(button)
    }
    func buildControls() {
        add("timer", "Temporizador") { [weak self] in self?.configure(mode: "timer") }
        add("stopwatch", "Cronómetro") { [weak self] in self?.configure(mode: "stopwatch") }
        for key in ["timer", "stopwatch"] { buttons[key]?.externalSelection = true }
        add("deep", "Profundo") { [weak self] in self?.configure(kind: "deep") }
        add("shallow", "Superficial") { [weak self] in self?.configure(kind: "shallow") }
        for key in ["deep", "shallow"] { buttons[key]?.externalSelection = true }
        for minutes in [25, 50, 90] {
            add(String(minutes), String(minutes)) { [weak self] in self?.configure(minutes: minutes) }
        }
        add("edit", "Editar minutos") { [weak self] in self?.dial.edit() }
        add("start", "Empezar    ⌘ ↵") { [weak self] in self?.switchRequestedAt = ProcessInfo.processInfo.systemUptime; self?.beginSession() }
        buttons["start"]?.primary = true
        buttons["start"]?.keyEquivalent = "\r"
        buttons["start"]?.keyEquivalentModifierMask = .command
        add("pause", "Pausar") { [weak self] in
            guard let self else { return }
            perform { if self.reading.snapshot().active?.phase == "running" { try self.commands.pause() }
                      else { try self.commands.resume() } }
        }
        add("finish", "Terminar") { [weak self] in
            guard let self else { return }
            self.switchRequestedAt = ProcessInfo.processInfo.systemUptime
            do {
                try self.commands.finish()
                completeFromCurrentState()
            } catch { message = "No se ha podido guardar. Mantén la app abierta." }
            refresh()
        }
        for key in ["pause", "finish"] { buttons[key]?.capsule = true }
        buttons["finish"]?.keyEquivalent = "."
        buttons["finish"]?.keyEquivalentModifierMask = .command
    }
}

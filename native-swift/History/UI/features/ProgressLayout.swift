import AppKit

extension HistoryScreen {
    func buildProgress(_ snapshot: HistoryProgressSnapshot) -> CGFloat {
        let selected = selectedDay.flatMap { snapshot.days.indices.contains($0) ? snapshot.days[$0] : nil }
        let caption: String
        if let selected {
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "es"); formatter.dateFormat = "EEEE d"
            caption = formatter.string(from: selected.date).capitalized
        } else { caption = "Últimos 7 días" }
        label(caption, y: 26)
        let total = label(HistoryStyle.duration(selected?.totalMs ?? snapshot.totalMs), y: 43, height: 48, size: 40, muted: false)
        total.attributedStringValue = NSAttributedString(string: total.stringValue,
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 40, weight: .light), .kern: -1.5,
                         .foregroundColor: HistoryStyle.foreground(dark)])
        label(HistoryStyle.breakdown(deep: selected?.deepMs ?? snapshot.days.reduce(0) { $0 + $1.deepMs },
              shallow: selected?.shallowMs ?? snapshot.days.reduce(0) { $0 + $1.shallowMs }), y: 101, size: 11)
        let chart = self.chart ?? HistoryChart(days: snapshot.days, dark: dark, goal: nil)
        self.chart = chart
        chart.days = snapshot.days; chart.dark = dark; chart.goal = optionsOpen ? snapshot.goalMinutes : nil
        chart.selected = { [weak self] index in
            guard let self, self.selectedDay != index else { return }
            self.selectedDay = index; self.refresh()
        }
        chart.frame = NSRect(x: 32, y: 143, width: max(0, bounds.width - 64), height: 138)
        if chart.superview == nil { content.addSubview(chart) }
        chart.needsDisplay = true; chart.needsLayout = true
        button((optionsOpen ? "▾ " : "▸ ") + "Opciones de historial", id: "history-options", y: 294, width: 160) { [weak self] in
            self?.optionsOpen.toggle(); self?.refresh()
        }.secondary = true
        var y: CGFloat = 323
        if optionsOpen {
            label("Meta diaria · profundo", y: y + 6)
            let width = bounds.width
            button("−", id: "goal-down", x: width - 154, y: y, width: 28) { [weak self] in
                self?.perform { try self?.progress.changeGoal(by: -30) }
            }
            let goal = HistoryStyle.label(HistoryStyle.goal(snapshot.goalMinutes), dark: dark, muted: false)
            goal.frame = NSRect(x: width - 124, y: y + 6, width: 64, height: 18); goal.alignment = .center; content.addSubview(goal)
            button("+", id: "goal-up", x: width - 60, y: y, width: 28) { [weak self] in self?.perform { try self?.progress.changeGoal(by: 30) } }
            y += 40
            if let options = calendarOptions?() {
                options.frame.origin = NSPoint(x: 32, y: y); options.frame.size.width = width - 64
                content.addSubview(options); y += options.frame.height + 12
            }
            if let exportDestination {
                button("Exportar sesiones", id: "history-export", y: y) { [weak self] in
                    self?.perform { try self?.progress.export(to: exportDestination) }
                }; y += 36
            }
        }
        return y
    }
    func buildObjectives(_ snapshot: HistoryProgressSnapshot, y: CGFloat) -> CGFloat {
        label("Por objetivo", y: y + 7, muted: false).font = .systemFont(ofSize: 11, weight: .medium)
        let track = HistoryPeriodTrack(frame: NSRect(x: bounds.width - 197, y: y, width: 165, height: 32))
        track.dark = dark; content.addSubview(track)
        let choices: [(String, String, CGFloat, CGFloat)] = [("Hoy", "today", 2, 39), ("Semana", "week", 41, 62), ("30 días", "month", 103, 60)]
        for choice in choices {
            let control = button(choice.0, id: "period-" + choice.1, x: track.frame.minX + choice.2,
                                 y: y + 2, width: choice.3) { [weak self] in self?.perform { try self?.progress.changePeriod(choice.1) } }
            control.selected = snapshot.period == choice.1; control.secondary = !control.selected
            control.setAccessibilityValue(control.selected ? "Seleccionado" : "")
        }
        let total = snapshot.objectives.reduce(0) { $0 + $1.totalMs }
        label(total > 0 ? "\(HistoryStyle.duration(total)) de trabajo · \(snapshot.objectives.count) \(snapshot.objectives.count == 1 ? "objetivo" : "objetivos")" :
            "Aún no hay sesiones guardadas en este periodo.", y: y + 42)
        var next = y + 65
        for objective in snapshot.objectives.prefix(6) {
            let row = HistoryObjectiveRow(value: objective, dark: dark)
            row.frame = NSRect(x: 32, y: next, width: max(0, bounds.width - 64), height: 61)
            content.addSubview(row); next += 61
        }
        if let others = snapshot.others {
            let summary = HistoryObjectiveRow(value: others, dark: dark, disclosure: othersOpen)
            summary.frame = NSRect(x: 32, y: next, width: bounds.width - 64, height: 61)
            content.addSubview(summary)
            let toggle = button("", id: "objective-others", y: next, width: bounds.width - 64) { [weak self] in
                self?.othersOpen.toggle(); self?.refresh()
            }
            toggle.frame.size.height = 61; toggle.setAccessibilityLabel(others.name)
            toggle.setAccessibilityValue(othersOpen ? "Expandido" : "Contraído")
            next += 61
            if othersOpen {
                for value in snapshot.objectives.dropFirst(6) {
                    let row = HistoryObjectiveRow(value: value, dark: dark)
                    row.frame = NSRect(x: 32, y: next, width: bounds.width - 64, height: 61)
                    content.addSubview(row); next += 61
                }
            }
        }
        return next + 24
    }
}

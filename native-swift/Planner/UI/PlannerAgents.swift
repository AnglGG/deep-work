import AppKit

/// One thread on the agents lane: its box (first turn to last turn or wait), the hatched turns and the warm waits.
struct PlannerAgentPlacement {
    var agent: PlannerAgent
    var frame: NSRect
    var turns: [NSRect]
    var waits: [NSRect]
}

extension PlannerGeometry {
    /// Threads at the same time share the lane in columns, like overlapping blocks.
    func agentPlacements(_ agents: [PlannerAgent]) -> [PlannerAgentPlacement] {
        guard agentsWidth > 0 else { return [] }
        var result: [PlannerAgentPlacement] = []
        for day in days.indices {
            let mine = agents.filter { $0.end > days[day] && $0.start < dayEnd(day) }
            let lanes = Self.lanes(mine.map { (id: $0.id, start: $0.start, end: max($0.end, $0.start.addingTimeInterval(20 * 60))) })
            for agent in mine {
                let (lane, count) = lanes[agent.id] ?? (0, 1)
                let width = (agentsWidth - CGFloat(count - 1) * 3) / CGFloat(count)
                let x = agentsX(day) + CGFloat(lane) * (width + 3)
                guard let box = fill(agent.start, agent.end, day: day, x: x, width: width) else { continue }
                result.append(PlannerAgentPlacement(agent: agent, frame: NSRect(x: box.minX, y: box.minY, width: box.width, height: max(box.height, 18)),
                    turns: agent.turns.compactMap { fill($0.start, $0.end, day: day, x: x, width: width) },
                    waits: agent.waits.compactMap { fill($0.start, $0.end, day: day, x: x, width: width) }))
            }
        }
        return result
    }
}

extension PlannerText {
    /// «Presupuestos compartidos · Budgy», then «Agente 1 h 40 · esperó tu respuesta 35 min».
    static func agent(_ agent: PlannerAgent) -> String {
        let head = agent.title + separator + (agent.project ?? "Sin proyecto")
        var line = "Agente " + duration(agent.minutes)
        if agent.waitedMinutes > 0 { line += separator + "esperó tu respuesta " + duration(agent.waitedMinutes) }
        return head + "\n" + line + "\nHilo de T3: solo lectura"
    }
}

extension PlannerGrid {
    /// The agents lane: a grey outline per thread, hatched where a turn ran, warm where it waited for Ángel.
    func drawAgents(_ dirtyRect: NSRect) {
        let placements = geometry.agentPlacements(state.agents)
        guard !placements.isEmpty else { return }
        let name: [NSAttributedString.Key: Any] = [.font: PlannerText.quietTitleFont, .foregroundColor: palette.foreground]
        let sub: [NSAttributedString.Key: Any] = [.font: PlannerText.subFont, .foregroundColor: palette.muted]
        let warn: [NSAttributedString.Key: Any] = [.font: PlannerText.subFont, .foregroundColor: palette.distraction]
        for placement in placements where placement.frame.intersects(dirtyRect) {
            let rect = placement.frame, radius = min(6, rect.height / 2)
            for wait in placement.waits {
                palette.distractionFill.setFill(); NSBezierPath(continuousRect: wait, radius: 3).fill()
                palette.distraction.setFill(); NSRect(x: wait.minX, y: wait.minY, width: 3, height: wait.height).fill()
            }
            for turn in placement.turns {
                palette.background.setFill(); NSBezierPath(continuousRect: turn, radius: radius).fill()
                PlannerOverlay.hatch(turn, color: palette.agentStripe, period: 6, radius: radius)
            }
            // The outline spans first to last turn; waits are inside it, drawn in the warning colour.
            let outline = NSBezierPath(continuousRect: rect.insetBy(dx: 0.75, dy: 0.75), radius: radius); outline.lineWidth = 1.5
            palette.agent.setStroke(); outline.stroke()
            guard rect.height >= 17 else { continue }
            let inner = NSRect(x: rect.minX + 7, y: rect.minY + 2, width: rect.width - 11, height: rect.height - 4)
            NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: inner).addClip()
            let tail = NSMutableParagraphStyle(); tail.lineBreakMode = .byTruncatingTail
            NSAttributedString(string: placement.agent.title, attributes: name.merging([.paragraphStyle: tail]) { _, new in new })
                .draw(with: NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: PlannerText.titleLine), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            if rect.height >= 34 {
                let line = (placement.agent.project ?? "Sin proyecto") + PlannerText.separator + PlannerText.duration(placement.agent.minutes)
                NSAttributedString(string: line, attributes: sub.merging([.paragraphStyle: tail]) { _, new in new })
                    .draw(with: NSRect(x: inner.minX, y: inner.minY + PlannerText.titleLine, width: inner.width, height: PlannerText.titleLine), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
            NSGraphicsContext.restoreGraphicsState()
            // The wait's own label when it is tall enough: «Esperó 35 min».
            for (wait, interval) in zip(placement.waits, placement.agent.waits) where wait.height >= 16 {
                let minutes = Int((interval.duration / 60).rounded())
                let tail = NSMutableParagraphStyle(); tail.lineBreakMode = .byTruncatingTail
                NSAttributedString(string: "Esperó " + PlannerText.duration(minutes), attributes: warn.merging([.paragraphStyle: tail]) { _, new in new })
                    .draw(with: NSRect(x: wait.minX + 7, y: wait.minY + 1, width: max(0, wait.width - 10), height: PlannerText.titleLine),
                          options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
        }
    }
    func agentTip(at point: NSPoint) -> String? {
        geometry.agentPlacements(state.agents).last { $0.frame.contains(point) }.map { PlannerText.agent($0.agent) }
    }
}

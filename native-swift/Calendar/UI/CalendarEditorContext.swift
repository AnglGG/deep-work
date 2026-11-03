import AppKit

extension CalendarEditor {
    var context: String {
        guard let screen else { return "" }
        if let segment = screen.selectedSegment {
            var value = CalendarFormat.duration(segment.elapsedMs)+" efectivos · "+(segment.kind == "shallow" ? "Superficial":"Profundo")
            if segment.source == "manual" { value += " · Manual" }
            if let key = segment.plannedKey { value += "\nPrevisto: "+(screen.plansByKey[key]?.event.title ?? "Bloque vinculado") }
            return value
        }
        guard let event else { return manual ? "Los minutos siguen el intervalo hasta que los edites.":"" }
        var value = screen.plansByKey[event.planKey].map {
            $0.elapsedMs > 0 ? CalendarFormat.duration($0.elapsedMs)+" efectivos vinculados":"Sin tiempo registrado · resultado opcional"
        } ?? ""
        if (value.isEmpty || value == "Sin tiempo registrado · resultado opcional"),
           (CalendarDates.parse(event.start) ?? .distantPast) > screen.presentationNow(),
           let minutes = screen.controller.plannedMinutes(event) {
            value = "Inicio anticipado · \(minutes) min · plan intacto"
        }
        if event.recurrent { value += "\nSolo esta ocurrencia. Elimina la serie en Calendario de macOS." }
        return value
    }
}
extension CalendarScreen {
    func editorNode() -> CalendarEventControl? {
        let matching = timeline.nodes.filter { node in
            if let segment = selectedSegment {
                return node.segment?.sessionID == segment.sessionID && node.segment?.index == segment.index
            }
            return node.segment == nil && node.event.occurrenceKey == selected?.occurrenceKey
        }
        return matching.first {
            let rect = $0.convert($0.bounds,to:self).intersection(scroll.frame)
            return !rect.isEmpty && rect.maxY > sticky.frame.maxY
        } ?? matching.first
    }
    func layoutEditor() {
        guard let editor else { return }
        let area = scroll.frame.insetBy(dx:8,dy:8)
        let width = min(340,area.width)
        editor.frame.size.width = width
        let height = min(editor.preferredHeight,area.height)
        let visible = NSRect(x:scroll.frame.minX,y:sticky.frame.maxY,width:scroll.frame.width,height:max(0,scroll.frame.maxY-sticky.frame.maxY))
        let source = editorNode().map { $0.convert($0.bounds,to:self) } ?? timeline.selection.map { timeline.convert($0,to:self) }
        let anchor = source?.intersection(visible)
        var x = area.midX-width/2, y = area.minY
        if let anchor, !anchor.isEmpty {
            if anchor.maxX+10+width <= area.maxX { x = anchor.maxX+10 }
            else if anchor.minX-10-width >= area.minX { x = anchor.minX-10-width }
            y = min(max(area.minY,anchor.minY),area.maxY-height)
        }
        editor.present(at: NSRect(x:x,y:y,width:width,height:height), from: anchor)
        editor.needsLayout = true; editor.needsDisplay = true
    }
}

import AppKit

final class CalendarEditorBody: NSView {
    override var isFlipped: Bool { true }
}
extension CalendarEditor {
    var rows: [(String, NSControl)] {
        [("Título",title),("Inicio · fecha y hora",start),("Final · fecha y hora",end),("Tipo de actividad",kind),
         ("Qué quieres terminar",expectation),("",priority),("Resultado · opcional",outcome),("Minutos efectivos",effective)]
            .filter { !$0.1.isHidden }
    }
    var footerHeight: CGFloat { controls[2...3].contains { !$0.isHidden } ? 88:52 }
    func configureBody() {
        viewport.drawsBackground = false; viewport.hasVerticalScroller = true; viewport.autohidesScrollers = true
        viewport.documentView = body; addSubview(viewport)
        for (_,view) in rows { body.addSubview(view) }
        for _ in 0..<12 {
            let label = NSTextField(wrappingLabelWithString: ""); label.isSelectable = true
            labels.append(label); body.addSubview(label)
        }
    }
    func configureFocus() {
        let cycle = (rows.map { $0.1 } + controls).filter { !$0.isHidden && $0.isEnabled }
        for index in cycle.indices { cycle[index].nextKeyView = cycle[(index+1)%cycle.count] }
    }
    @discardableResult func arrangeBody(width: CGFloat) -> CGFloat {
        guard let screen else { return 0 }
        let w = width-36; var y: CGFloat = 14, index = 0
        func label(_ text: String, size: CGFloat = 11, heading: Bool = false) {
            let view = labels[index]; index += 1; view.stringValue = text
            view.font = .systemFont(ofSize:size,weight:heading ? .medium:.regular)
            view.textColor = heading ? screen.style.foreground:screen.style.muted
            let height = ceil(view.cell!.cellSize(forBounds:NSRect(x:0,y:0,width:w,height:2000)).height)
            view.frame = NSRect(x:18,y:y,width:w,height:max(size+3,height)); y += view.frame.height+6
        }
        label(manual ? "Registrar trabajo":screen.selectedSegment != nil ? "Trabajo registrado":event == nil ? "Nuevo bloque":"Detalle del bloque",size:17,heading:true)
        let format = DateFormatter(); format.locale = Locale(identifier:"es_ES"); format.dateFormat = "d MMM yyyy, HH:mm"
        label(format.string(from:start.dateValue)+" → "+format.string(from:end.dateValue)); y += 6
        if !message.isEmpty { label(message); y += 4 }
        for (name,view) in rows {
            if !name.isEmpty { label(name) }
            view.frame = NSRect(x:18,y:y,width:w,height:26); y += 32
        }
        if !context.isEmpty { label(context); y += 4 }
        for unused in index..<labels.count { labels[unused].stringValue = ""; labels[unused].frame = .zero }
        return y+6
    }
    var preferredHeight: CGFloat { arrangeBody(width:frame.width)+footerHeight }
    override func layout() {
        super.layout()
        let height = arrangeBody(width:bounds.width)
        viewport.frame = NSRect(x:0,y:0,width:bounds.width,height:max(0,bounds.height-footerHeight))
        body.frame = NSRect(x:0,y:0,width:bounds.width,height:height)
        let w = (bounds.width-44)/2, y = bounds.height-42
        controls[1].frame = NSRect(x:18,y:y,width:w,height:28)
        controls[0].frame = NSRect(x:26+w,y:y,width:w,height:28)
        controls[2].frame = NSRect(x:18,y:y-36,width:100,height:28)
        controls[3].frame = NSRect(x:122,y:y-36,width:bounds.width-140,height:28)
    }
    override func draw(_ dirtyRect:NSRect) {
        guard let screen else { return }; let style = screen.style
        style.background.setFill(); NSBezierPath(roundedRect:bounds,xRadius:12,yRadius:12).fill()
        style.line.setStroke(); NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:12,yRadius:12).stroke()
        style.line.setFill(); NSRect(x:18,y:bounds.height-footerHeight,width:bounds.width-36,height:1).fill()
    }
}

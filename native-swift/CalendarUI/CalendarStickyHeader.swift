import AppKit

final class CalendarStickyHeader:NSView {
    weak var screen:CalendarScreen?
    override var isFlipped:Bool{true}
    override func draw(_ dirtyRect:NSRect){
        guard let screen else{return};let style=screen.style
        style.background.setFill();bounds.fill()
        let count=screen.controller.week ? 7:1,width=bounds.width/CGFloat(count)
        let format=DateFormatter();format.locale=Locale(identifier:"es_ES");format.dateFormat="EEE d"
        for day in 0..<count{
            let date=Calendar.current.date(byAdding:.day,value:day,to:screen.controller.range.start)!
            style.text(format.string(from:date),in:NSRect(x:CGFloat(day)*width,y:5,width:width,height:20),weight:.medium,centered:true)
        }
        if count==1{for(i,text)in ["Previsto","Realizado"].enumerated(){style.text(text,in:NSRect(x:CGFloat(i)*width/2,y:28,width:width/2,height:18),color:style.muted,centered:true)}}
    }
}

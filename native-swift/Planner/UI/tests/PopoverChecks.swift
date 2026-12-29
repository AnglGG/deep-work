import AppKit
@testable import PlannerUI

/// The card in the system's popover is placed by the popover. A state that arrived with it open (another block's change, saved)
/// moved it to the calendar's coordinates: the popover stayed on screen with nothing in it.
func popoverChecks(_ checks:Checks)throws{
    let view=PlannerView(state:state(.day)),window=host(view);defer{_=window}
    view.detail={PlannerBlockDetail(id:$0,title:$0,when:"hoy",color:.orange,calendar:"Google",editable:true)}
    view.showDetail("design")
    guard let card=view.card else{throw NSError(domain:"popover: no card",code:1)}
    // These windows are never on screen, so the popover is told here: the card inside its margin, open or still opening.
    card.floats=false
    for (name,popover) in [("opening",nil),("open",SystemPopover(NSView(),onClose:{}))] as [(String,SystemPopover?)]{
        view.popover=popover;card.setFrameOrigin(NSPoint(x:13,y:13))
        var items=monday;items.removeAll{$0.id=="mail"}
        view.update(state(.day,items:popover==nil ? items:monday))
        try checks.check("popover \(name): another block's change leaves the card inside it",view.card===card && card.frame.origin==NSPoint(x:13,y:13))
        view.needsLayout=true;view.layoutSubtreeIfNeeded();view.showDetail("design")
        try checks.check("popover \(name): so do a new layout and the card's own refresh",view.card===card && card.frame.origin==NSPoint(x:13,y:13))
    }
    view.closeDetail()
}

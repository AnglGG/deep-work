import AppKit
@testable import PlannerUI

/// The review's agent figures: «tu tiempo» against «agentes», the wait for Ángel and the week strip. The day view has no
/// agents lane (Ángel, 16/11/2026: with many threads at once it could not be read).
func agentReviewChecks(_ root:URL,_ checks:Checks)throws{
    // The review: «tu tiempo» against «agentes», the wait, «Varios proyectos» last and faint, the week strip.
    for dark in [false,true]{
        let view=PlannerView(state:state(.week));view.frame=NSRect(x:0,y:0,width:1280,height:1500)
        _=host(view,dark:dark)
        let panel=view.review!
        try checks.check("Review (\(dark ? "dark":"light")): figure cards, wait, «Varios proyectos» last, a strip and the suggested questions",
            panel.wait.stringValue=="Esperaron tu respuesta 2 h 05. Sobre todo el miércoles."
            && panel.rows.last?.label.stringValue.contains("Varios proyectos")==true && panel.questions.count==3)
        try snapshot(panel,root.appendingPathComponent("review-agents-\(dark ? "dark":"light").png"))
    }
}

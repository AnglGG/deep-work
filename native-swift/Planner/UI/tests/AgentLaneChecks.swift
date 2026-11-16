import AppKit
@testable import PlannerUI

/// The day view's agents lane: T3 threads beside Ángel's blocks, grey and hatched, warm where they waited for him.
func agentLaneChecks(_ root:URL,_ checks:Checks)throws{
    let budgy=PlannerAgent(id:"a",title:"Presupuestos compartidos",project:"Budgy",turns:[span(9,10),span(10.6,11.4)],waits:[span(10,10.6)])
    let loose=PlannerAgent(id:"b",title:"Logs del servidor",turns:[span(9.5,10.2)])
    try checks.check("An agent spans its first turn to its last turn or wait; minutes count turns only",
        budgy.start==at(9) && budgy.end==at(11.4) && budgy.minutes==108 && budgy.waitedMinutes==36)
    try checks.check("The agent's help tag: title · project, then agent time and wait, read-only",
        PlannerText.agent(budgy)=="Presupuestos compartidos · Budgy\nAgente 1 h 48 · esperó tu respuesta 36 min\nHilo de T3: solo lectura"
        && PlannerText.agent(loose).hasPrefix("Logs del servidor · Sin proyecto\nAgente 42 min\n"))
    var day=state(.day,items:[sem,mail]);day.agents=[budgy,loose]
    let plain=PlannerGeometry(state:state(.day,items:[sem,mail]),width:900)
    let lane=PlannerGeometry(state:day,width:900)
    let before=plain.placements([sem,mail],mode:.day).first{$0.item.id=="sem"}!.frame
    let after=lane.placements([sem,mail],mode:.day).first{$0.item.id=="sem"}!.frame
    let placed=lane.agentPlacements(day.agents)
    try checks.check("A wide day gives the agents a lane on the right; the blocks keep their left edge and end before it",
        lane.agentsWidth==PlannerGeometry.agentsWidth && abs(after.minX-before.minX)<0.5 && after.maxX<=lane.agentsX(0)
        && placed.count==2 && placed.allSatisfy{$0.frame.minX>=lane.agentsX(0)-0.5 && $0.frame.maxX<=lane.agentsX(0)+lane.agentsWidth+0.5})
    try checks.check("Threads at the same time share the lane side by side",placed[0].frame.maxX<=placed[1].frame.minX+0.5
        && placed[0].turns.count==2 && placed[0].waits.count==1)
    try checks.check("No lane in narrow columns, the week or without agents",
        PlannerGeometry(state:day,width:300).agentsWidth==0 && plain.agentsWidth==0
        && { var week=state(.week);week.agents=[budgy];return PlannerGeometry(state:week,width:1400).agentsWidth==0 }())
    for dark in [false,true]{
        let view=PlannerView(state:day);view.frame=NSRect(x:0,y:0,width:960,height:700)
        _=host(view,dark:dark);view.scroll(toHour:8)
        let frame=view.grid.geometry.agentPlacements(day.agents)[0].frame
        try checks.check("Hovering an agent shows its help tag (\(dark ? "dark":"light"))",
            view.grid.view(view.grid,stringForToolTip:0,point:NSPoint(x:frame.midX,y:frame.midY),userData:nil).hasPrefix("Presupuestos compartidos · Budgy"))
        try snapshot(view,root.appendingPathComponent("agents-\(dark ? "dark":"light")-day.png"))
    }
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

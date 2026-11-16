import AppKit

/// The only place with colour values in PlannerUI (a check rejects literals elsewhere): the shared light/dark tokens
/// (tokens.css), resolved by the appearance each view draws in. Plan = outline, real = fill.
struct PlannerPalette {
    static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor { Theme.rgb(hex, alpha) }
    var background: NSColor { Theme.surface }
    /// Today's column.
    var today: NSColor { Theme.today }
    var panel: NSColor { Theme.aside }
    var foreground: NSColor { Theme.text }
    /// Text on a `foreground` fill (the hover ▶, the control's selected segment).
    var onForeground: NSColor { Theme.onPrimary }
    /// Raised controls (buttons, the selected segment).
    var control: NSColor { Theme.control }
    var segment: NSColor { Theme.segOn }
    /// Event titles.
    var eventText: NSColor { Theme.text3 }
    var muted: NSColor { Theme.text2 }
    /// Hour lines.
    var line: NSColor { Theme.grid }
    /// Column and header separators.
    var separator: NSColor { Theme.hair }
    var border: NSColor { Theme.line }
    var soft: NSColor { Theme.track }
    var hover: NSColor { Theme.color(0x000000, 0xFFFFFF, alpha: 0.06, darkAlpha: 0.08) }
    var shadow: NSColor { Theme.black }
    var clear: NSColor { NSColor.clear }

    static let deep = Theme.deep, shallow = Theme.shallow, event = Theme.event
    func outline(_ depth: PlannerDepth) -> NSColor { depth == .deep ? Self.deep : Self.shallow }
    /// What really happened inside a block («relleno»).
    func fill(_ depth: PlannerDepth) -> NSColor { depth == .deep ? Theme.deepFill : Theme.shallowFill }
    var event: NSColor { Self.event }
    var proposal: NSColor { Theme.text2 }
    /// The block being worked on now.
    var active: NSColor { Theme.accent }
    var activeShadow: NSColor { Theme.accent }
    var routine: NSColor { Theme.muted }
    /// The open routine check's ring.
    var check: NSColor { Theme.text2 }
    /// A done routine: neutral fill.
    var routineDone: NSColor { Theme.routineFill }
    /// iPhone hatching over the grid and the legend swatch.
    /// The activity strip: work as a soft ink ground with an ink bar, «otro» fainter; distraction keeps its warm colours.
    var activityWork: NSColor { Theme.color(0x1A1A18, 0xF2F2EE, alpha: 0.11, darkAlpha: 0.13) }
    var hatch: NSColor { Theme.phoneStripe }
    var hatchSwatch: NSColor { Theme.color(0x6B6B67, 0xC8C8C3, alpha: 0.45, darkAlpha: 0.35) }
    var hatchBorder: NSColor { Theme.lineStrong }
    /// Distraction inside a deep block: its stripes and its app names.
    var distraction: NSColor { Theme.warnText }
    var distractionFill: NSColor { Theme.warnBackground }
    var warnLine: NSColor { Theme.warnLine }
    var now: NSColor { Theme.now }
    /// A T3 thread on the agents lane: grey outline and stripes (`--agent`), never filled like Ángel's own time.
    var agent: NSColor { Theme.muted }
    var agentStripe: NSColor { Theme.lineStrong }
    /// Neutral project bars of the review panel.
    var bar: NSColor { Theme.color(0x18181A, 0xEDEDEA, alpha: 0.6) }
    var riskBackground: NSColor { Theme.warnBackground }
    /// Deadline flags: amber outline and ground when the task is at risk, a neutral 3:1 outline otherwise.
    var deadlineRiskLine: NSColor { Theme.warnText }
    var deadlineLine: NSColor { Theme.event }
    /// Guest discs of BloquePopover and BloqueEditor, picked by the guest's address.
    static let avatars = [rgb(0x5B6B8C), rgb(0x8C6A5B), rgb(0x6B8C5B), rgb(0x7A5B8C), rgb(0x5B8C86), rgb(0x8C5B6E)]
    static func avatar(_ key: String) -> NSColor { avatars[Int(key.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }) % avatars.count] }
}

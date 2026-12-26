import AppKit
import MotionSystem

/// One box of the calendar («Cielo»): a planned block is an outline in its hour's colour, worked time is filled with it,
/// someone else's event is a quiet grey, and a block whose time passed unmeasured offers «Lo hice». The body lets mouse
/// events through to the grid (move, resize); only its controls take clicks.
final class PlannerItemView: NSView {
    var placement: PlannerPlacement { didSet { writtenHours = nil; writtenStart = nil; refresh() } }
    var palette: PlannerPalette
    var now: Date { didSet { writtenHours = nil } }
    var calendar: Calendar { didSet { writtenHours = nil; writtenStart = nil } }
    var hovered = false { didSet { if hovered != oldValue { refreshControls(); needsDisplay = true } } }
    var related = false { didSet { if oldValue != related { needsDisplay = true } } }
    /// Selected (BloqueGestos 2): an ink outline.
    var selected = false { didSet { if selected != oldValue { refreshControls(); needsDisplay = true } } }
    /// The next block of today that can start: under way now, its ▶ shows at rest; the others only on hover or selection.
    var next = false { didSet { if next != oldValue { refreshControls(); needsDisplay = true } } }
    /// The resize grip at the bottom edge: on a block selected by a click and while it is being moved or resized;
    /// gone once the pointer lets go of a drag (the block stays selected).
    var grip = false { didSet { if grip != oldValue { needsDisplay = true } } }
    /// The grip is drawn only where the bottom edge resizes: an own block, tall enough, and not finished.
    var showsGrip: Bool {
        grip && item.editable && item.kind == .block && !(item.finished && !item.active) && bounds.height >= 24
    }
    /// The drag under way comes over this block and there is no room for it later: it stays at its hour.
    var stuck = false { didSet { if stuck != oldValue { refresh() } } }
    /// The drag under way changes this block's hours: a narrow column says them too.
    var changing = false { didSet { if changing != oldValue { needsDisplay = true } } }
    /// The block's controls, each made the first time it shows: a week of blocks would otherwise carry six hidden buttons each.
    private(set) lazy var play: PlannerStartButton? = item.kind == .block ? add(.play, PlannerStartButton()) { view in
        view.handler = { [weak self] in
            guard let self else { return }
            if finishable { finish() } else if resumable { resume() } else if startable { start() }
        }
    } : nil
    /// «Lo hice» on a block whose time passed with nothing measured, and «Reajustar» on one a meeting landed on.
    private(set) lazy var didIt: PlannerPill? = item.kind == .block ? add(.didIt, PlannerPill("Lo hice", style: .bare)) { view in
        view.handler = { [weak self] in self.map { $0.readjustable ? $0.onReadjust($0.item.id) : $0.onDidIt($0.item.id) } }
    } : nil
    /// «Mover a 17:00» beside «Lo hice», where the whole title still fits; its menu and VoiceOver always have it.
    private(set) lazy var move: PlannerPill? = item.kind == .block ? add(.move, PlannerPill("", style: .bare)) { view in
        view.handler = { [weak self] in
            // The second click of a double one: what it would press now may say another hour.
            if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount > 1 { return }
            self?.moveLater()
        }
    } : nil
    /// +15 min · Pausar · Terminar on the block in progress, where it has room.
    private(set) lazy var extend: PlannerPill? = item.kind == .block ? add(.extend, PlannerPill("+15 min", style: .quiet)) { view in
        view.handler = { [weak self] in self.map { $0.onExtend($0.item.id) } }
    } : nil
    private(set) lazy var pause: PlannerPill? = item.kind == .block ? add(.pause, PlannerPill("Pausar", style: .quiet)) { view in
        view.handler = { [weak self] in self.map { $0.onPause($0.item.id) } }
    } : nil
    private(set) lazy var end: PlannerPill? = item.kind == .block ? add(.end, PlannerPill("Terminar", style: .bright)) { view in view.handler = { [weak self] in self?.finish() } } : nil
    /// «Unirse» on the meeting under way or about to begin.
    private(set) lazy var join: PlannerPill? = item.kind == .session ? nil : add(.join, PlannerPill("Unirse", style: .bright)) { view in
        view.compact = true; view.handler = { [weak self] in if let self, let link = item.joinURL { onJoin(link) } }
    }
    private enum Control { case play, didIt, move, extend, pause, end, join }
    private var made: Set<Control> = []
    private func add<View: NSView>(_ which: Control, _ view: View, _ set: (View) -> Void) -> View { made.insert(which); set(view); view.isHidden = true; addSubview(view); return view }
    /// The control if it is there or has to be: one never shown is not made only to stay hidden.
    private func control<View: NSView>(_ which: Control, _ path: KeyPath<PlannerItemView, View?>, shown: Bool) -> View? {
        guard shown || made.contains(which) else { return nil }
        let view = self[keyPath: path]; view?.isHidden = !shown
        return view
    }
    /// Whether it shows now, without making it.
    private func shows(_ which: Control, _ path: KeyPath<PlannerItemView, PlannerPill?>) -> PlannerPill? {
        made.contains(which) ? self[keyPath: path].flatMap { $0.isHidden ? nil : $0 } : nil
    }
    let countdown: PlannerCountdownView?
    var onStart: (String) -> Void = { _ in }, onFinish: (String) -> Void = { _ in }
    var onResume: (String) -> Void = { _ in }, onExtend: (String) -> Void = { _ in }, onPause: (String) -> Void = { _ in }
    var onDidIt: (String) -> Void = { _ in }, onReadjust: (String) -> Void = { _ in }
    var onJoin: (String) -> Void = { _ in }, onMoveLater: (String, Date) -> Void = { _, _ in }
    /// A task's circle on the block: its id and whether it is done now.
    var onPart: (String, Bool) -> Void = { _, _ in }
    /// The primary action (VoiceOver's press, as a click): opens the block's or event's card.
    var onOpen: (String) -> Void = { _ in }
    override var isFlipped: Bool { true }
    var item: PlannerItem { placement.item }

    // MARK: what it is

    enum Look { case planned, running, done, unmeasured, event }
    var look: Look {
        switch item.kind {
        case .event: return .event
        case .session: return .done
        case .block:
            if item.active { return .running }
            if item.session != nil { return .done }
            return item.end <= now ? .unmeasured : .planned
        }
    }
    var startable: Bool { item.kind == .block && !item.done && !item.active && !item.finished && item.session == nil }
    /// The block's own session runs.
    var finishable: Bool { item.kind == .block && item.active }
    /// Its session was finished: never ▶ again.
    var finishedBlock: Bool { item.kind == .block && item.finished && !item.active }
    /// A finished block whose session can go on: ↻ «Reanudar bloque» on hover, in its menu and its actions.
    var resumable: Bool { finishedBlock && item.resumable }
    /// «Lo hice»: an own block whose hours passed with no session.
    var canClaim: Bool { item.missed(at: now) }
    /// Where it would go, in words (`whole`: with the hour of tomorrow too).
    func moveLabel(whole: Bool) -> String? { canClaim ? PlannerText.move(item, now: now, calendar, whole: whole) : nil }

    /// A meeting landed on it and it has not begun.
    var clashes: Bool { item.clash && look == .planned && item.editable }
    /// «Reajustar» pushes the day around it; not one with guests, that nothing moves.
    var readjustable: Bool { clashes && !item.guests }
    /// The block's own small action, if any.
    var offersAction: Bool { canClaim || readjustable }

    init(_ placement: PlannerPlacement, palette: PlannerPalette, now: Date, calendar: Calendar) {
        self.placement = placement; self.palette = palette; self.now = now; self.calendar = calendar
        countdown = placement.item.kind == .block ? PlannerCountdownView() : nil
        super.init(frame: placement.frame)
        if let countdown { addSubview(countdown); countdown.isHidden = true }
        setAccessibilityElement(true)
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }
    func start() { onStart(item.id) }
    func finish() { onFinish(item.id) }
    func resume() { onResume(item.id) }
    func moveLater() { if let to = item.moveTo { onMoveLater(item.id, to) } }

    // MARK: measures

    /// The part a later cascaded lane leaves uncovered.
    var visibleWidth: CGFloat { min(bounds.width, placement.uncovered ?? bounds.width) }
    /// The week's columns (and split lanes): 13 pt titles that wrap, and no hours at the right.
    var narrow: Bool { visibleWidth < 200 }
    var radius: CGFloat { bounds.height < 30 ? 9 : 14 }
    /// Thin, but for the one that runs and the chosen one: what is still to come was read before its name.
    var border: CGFloat { look != .running && !selected && (placement.week || look != .unmeasured) ? 1 : bounds.height < 22 ? 1.5 : 2 }
    var textInset: CGFloat { visibleWidth < 90 ? 6 : narrow ? (visibleWidth < 130 ? 9 : 13) : 16 }
    /// An hour of the week holds its title and its hours, two lines, only with less air over and under them.
    var topInset: CGFloat { narrow ? (bounds.height < 72 ? weekAir : 9) : bounds.height < 56 ? dayAir : 8 }
    private var dayAir: CGFloat { max(2, (bounds.height - PlannerText.titleLine - PlannerText.subLine) / 2) }
    private var weekAir: CGFloat { min(4, max(2, (bounds.height - 2 * PlannerText.narrowLine) / 2)) }
    var textWidth: CGFloat { max(1, visibleWidth - 2 * textInset) }
    /// The box keeps its true height: in one of half an hour or less it is the text that gets smaller, clear of the outline.
    var titleFont: NSFont { bounds.height < 22 ? PlannerText.lowFont : narrow || bounds.height < 28 ? PlannerText.narrowFont : PlannerText.titleFont }
    var titleLine: CGFloat { bounds.height < 22 ? PlannerText.lowLine : narrow || bounds.height < 28 ? PlannerText.narrowLine : PlannerText.titleLine }
    var trailingFont: NSFont { bounds.height < 22 ? PlannerText.lowSubFont : PlannerText.subFont }
    /// One row: the week's under 36 pt; the day's, where the title and when it is do not fit one under the other.
    private var oneLine: Bool { narrow ? placement.short : bounds.height < PlannerText.titleLine + PlannerText.subLine + 4 }
    /// The title row's top: centred in a box of one line.
    var titleTop: CGFloat { oneLine ? (bounds.height - titleLine) / 2 : topInset }
    /// The hour of a point inside the box.
    func hour(_ y: CGFloat) -> Double { placement.topHour + Double(y / max(1, placement.scale)) }
    /// Keep a stationary checklist legible. Never let a short break disappear between two rows.
    private func betweenRows(_ level: CGFloat) -> CGFloat {
        guard let row = bandLayout?.bands.bands.first(where: { $0.rect.minY < level && level < $0.rect.maxY }) else { return level }
        return level < row.rect.midY ? row.rect.minY : row.rect.maxY
    }
    /// The worked stretches inside the box, in its coordinates.
    var worked: [NSRect] {
        var inside = placement.fills.map { $0.offsetBy(dx: -placement.frame.minX, dy: -placement.frame.minY).intersection(bounds) }.filter { $0.height > 0 }
        // Preserve the actual break boundaries, even in a short block or in its header.
        if (look == .running || look == .done) && (!item.pauses.isEmpty || item.pausedSince != nil) {
            if look == .running, !inside.isEmpty {
                inside[0].size.height = inside[0].maxY
                inside[0].origin.y = 0
            }
            if !item.parts.isEmpty {
                for i in inside.indices {
                    let end = betweenRows(inside[i].maxY)
                    let limit = i + 1 < inside.count ? inside[i + 1].minY - 3 : bounds.height
                    if end > inside[i].minY, end <= limit { inside[i].size.height = end - inside[i].minY }
                }
            }
            return inside
        }
        // The lowest box, once finished, is all work: half of it would cut its words. Not when it was done at another hour.
        if look == .done, !inside.isEmpty, bounds.height <= PlannerGeometry.minimumHeight + 0.5 { return [bounds] }
        // While it runs, its name, its hours, the time left and its buttons have a place of their own, and colour is only for the time gone by: once that
        // is as much as this place takes, it fills at once and the level goes on under it. Without height for more than that, it is all of its colour.
        if look == .running, !narrow {
            guard large else { return [bounds] }
            if waiting { return [] }
            if rise < 1 { return [NSRect(x: 0, y: 0, width: bounds.width, height: head * rise)] }
            // The live level follows the clock even after a late start. History keeps the actual stretches.
            let level = betweenRows(max(head, inside.map(\.maxY).max() ?? 0))
            return [NSRect(x: 0, y: 0, width: bounds.width, height: min(bounds.height, level))]
        }
        if look == .done, oneLine, inside.count == 1, let clear = clearOfTitle(inside[0].minY, inside[0].maxY) {
            inside[0].origin.y = clear.from; inside[0].size.height = clear.to - clear.from
        }
        // With more lines, what is done begins and ends between two of them: it stays like that for good.
        if look == .done, !oneLine, inside.count == 1, item.parts.isEmpty {
            let stops = rowStops, from = inside[0].minY, to = inside[0].maxY
            func near(_ y: CGFloat, _ all: [CGFloat]) -> CGFloat { y > stops[0] && y < stops[stops.count - 1] ? all.min { abs($0 - y) < abs($1 - y) } ?? y : y }
            let start = from > 1 ? near(from, stops) : from, end = to < bounds.height - 1 ? near(to, stops.filter { $0 >= start + 3 }) : to
            if end >= start + 3 { inside[0].origin.y = start; inside[0].size.height = end - start }
        }
        return inside
    }
    /// Where one line ends and the next begins: over the name, between its lines, and over and under the hours.
    private var rowStops: [CGFloat] {
        let room = Int((textBottom - topInset - PlannerText.subLine) / titleLine), names = min(max(1, narrow ? Int((textBottom - topInset) / titleLine) : min(2, room)), PlannerText.wrap(item.title, width: titleWidth, font: titleFont).count)
        let under = topInset + CGFloat(names) * titleLine
        return (0...names).map { topInset + CGFloat($0) * titleLine } + [under + PlannerText.subLine]
    }
    /// It runs, and what has gone by is not yet as much as its place at the top.
    var waiting: Bool { large && item.pauses.isEmpty && item.pausedSince == nil && (placement.fills.map(\.maxY).max() ?? 0) - placement.frame.minY < head }
    /// How much of that place is filled, as it fills.
    private var rise: CGFloat = 1, riseClock = MotionClock(), waited = false
    private func fillUp() {
        let was = waited; waited = waiting
        guard was, !waited, large, Motion.canAnimate(self) else { return }
        rise = 0
        riseClock.start(for: self, frame: { [weak self] time in
            guard let self else { return false }
            rise = min(1, max(0, CGFloat(MotionSpring.smooth.value(at: time)))); needsDisplay = true; countdown?.needsDisplay = true
            return time < MotionSpring.smooth.settlingDuration
        }, stop: { [weak self] in guard let self else { return }; rise = 1; needsDisplay = true; countdown?.needsDisplay = true })
    }
    /// One line has no room over nor under an edge near the middle of its box: the work's edges give way by the least that
    /// lets it through whole, 7.5 pt between the two at most, and 6 in the week: its block says no minutes. nil when nothing cuts it, or nothing that near helps.
    private func clearOfTitle(_ from: CGFloat, _ to: CGFloat) -> (from: CGFloat, to: CGFloat)? {
        let height = bounds.height, line = titleLine, rest = titleTop, bottom = height + 1
        func cut(_ from: CGFloat, _ to: CGFloat) -> Bool {
            let edges = [from > 1 ? from : nil, to < height - 1 ? to : nil].compactMap { $0.map { $0...$0 } }
            let top = rest + Self.aside([(rest, line)], edges: edges, bottom: bottom)[0]
            return edges.contains { top < $0.lowerBound - 0.5 && top + line > $0.lowerBound + 0.5 }
        }
        guard cut(from, to) else { return nil }
        // The last place that leaves the line under it, and the first that leaves it over.
        let under = bottom - line - 0.1, over = line - 5 + 0.1
        var best: (from: CGFloat, to: CGFloat)?, least = CGFloat.infinity
        for a in [from, 0, under, over] { for b in [to, under, over, height] where b - a >= 3 {
            let moved = abs(a - from) + abs(b - to)
            if moved <= (narrow ? 6 : 7.5), moved < least, !cut(a, b) { best = (a, b); least = moved }
        } }
        return best
    }
    /// The right of the title is for the time left and the buttons of the running block, and for what cannot wait.
    var trailing: String? {
        if stuck { return "No cabe: se queda" }
        return nil
    }
    /// Its hours, or the time worked; the running block has its countdown.
    private var hours: String? {
        if let writtenHours { return writtenHours }
        let text = writeHours(); writtenHours = .some(text)
        return text
    }
    /// Written once for each placement: where the title ends asks for them again and again, at every layout and drawing.
    private var writtenHours: String??, writtenStart: String?
    private var startText: String { if let writtenStart { return writtenStart }; let text = PlannerText.clock(item.start, calendar); writtenStart = text; return text }
    private func writeHours() -> String? {
        switch look {
        case .running: nil
        case .done: (narrow ? "" : PlannerText.range(item, calendar) + PlannerText.separator) + PlannerText.duration(item.realMinutes) + (item.manual ? PlannerText.separator + "a mano" : "")
        default: PlannerText.range(item, calendar)
        }
    }
    /// One kind of thing in one place: under the title, always when it is (and what was done, what it took).
    var hoursBelow: Bool { !narrow && !oneLine && draft == nil && titleTop + titleLine + PlannerText.subLine <= textBottom }
    private var said: String { hours ?? PlannerText.range(item, calendar) }
    /// Whose it is goes after when it is, whole or not at all: neither the hours nor the title lose a letter to it.
    private var whose: String? { item.kind == .block ? item.project ?? item.source : nil }
    private func withProject(_ text: String, _ room: CGFloat, _ font: NSFont = PlannerText.subFont) -> String {
        guard let whose, case let all = text + PlannerText.separator + whose, PlannerText.width(all, font) <= room else { return text }
        return all
    }
    private var textBottom: CGFloat { bounds.height - (narrow && bounds.height < 72 ? weekAir : !narrow && bounds.height < 56 ? dayAir - 0.5 : bounds.height < 60 ? 4 : 8) }
    /// The trailing text only where the title keeps some room beside it.
    var trailingShown: String? {
        trailing.flatMap { PlannerText.width($0, trailingFont) + 20 + 60 + joinReserve <= textWidth ? $0 : nil }
    }
    var trailingLeft: CGFloat {
        let right = visibleWidth - textInset
        if let countdown, !countdown.isHidden { return countdown.frame.minX }
        return trailingShown.map { right - PlannerText.width($0, trailingFont) } ?? right
    }
    /// Room kept at the right of the title for its control, so showing it never covers or reflows the title.
    var controlReserve: CGFloat { ownReserve + joinReserve }
    private var joinReserve: CGFloat { shows(.join, \.join).map { $0.fittingWidth + 14 } ?? 0 }
    /// In the week ▶ comes with the pointer at the foot of the block, where no word reaches but whose it is; in a low one, over the end of its title while the pointer is there.
    private var playAtFoot: Bool { narrow && !underWay && !finishable && bounds.height >= PlannerStartButton.hit + (restingLines.last(where: { $0.text != whose }).map { $0.top + $0.height } ?? 0) }
    private var ownReserve: CGFloat {
        if offersAction, let didIt = shows(.didIt, \.didIt) { return didIt.fittingWidth + 16 + (shows(.move, \.move).map { $0.fittingWidth + 8 } ?? 0) }
        if smallPills { return trailingLeft - (shows(.pause, \.pause)?.frame.minX ?? trailingLeft) + 8 }
        if largePills, beside { return trailingLeft - (shows(.extend, \.extend)?.frame.minX ?? trailingLeft) + 8 }
        let offers = (startable && item.end > now) || resumable || (finishable && !largePills)
        // The week has no room to keep for what is not there: ▶ only where it rests, or under the words.
        return offers && item.kind == .block && (!narrow || underWay || finishable) ? PlannerStartButton.hit + 6 : 0
    }
    var titleWidth: CGFloat { max(1, trailingLeft - (trailingLeft < visibleWidth - textInset ? 20 : 0) - controlReserve - textInset) }

    // MARK: the running block's controls

    /// Tall enough for its big countdown and the three pills.
    var large: Bool { look == .running && visibleWidth >= 240 && bounds.height >= (beside ? 84 : 136) }
    /// Its buttons beside the time left; in three days, under it.
    private var beside: Bool { visibleWidth >= 560 }
    private var head: CGFloat { beside ? 48 : 94 }
    var largePills: Bool { large && draft == nil }
    /// From 30 pt, three quarters of an hour in the lowest window: Pausar and Terminar level with the title.
    var smallPills: Bool { look == .running && !large && bounds.height >= 30 && visibleWidth >= 380 && draft == nil }
    /// Its hour is now and it has not begun.
    private var underWay: Bool { item.kind == .block && next && item.start <= now && item.end > now && calendar.isDate(item.start, inSameDayAs: now) }
    var restsVisible: Bool {
        item.kind == .block && calendar.isDate(item.start, inSameDayAs: now) && item.end > now && (selected || next && item.start <= now)
    }
    /// ▶ shows on hover, and at rest on the block whose hour is now; the running block shows its pills, or ■ where they
    /// do not fit; a finished one, ↻ on hover while it can go on.
    func refreshControls() {
        let pills = largePills || smallPills
        if let play = control(.play, \.play, shown: !(draft != nil || stuck || readjustable || !(finishable ? !pills : finishedBlock ? resumable && hovered : startable && item.end > now && (hovered || underWay || !narrow && restsVisible)))) {
            play.resting = !hovered; play.mode = finishable ? .finish : finishedBlock ? .resume : .start
            play.setAccessibilityLabel(play.label + " «\(item.title)»")
        }
        // First, for the others are measured beside it.
        if let join = control(.join, \.join, shown: item.joinURL != nil && draft == nil && !stuck && !narrow) {
            join.low = bounds.height < 28; join.setAccessibilityLabel("Unirse a «\(item.title)»")
        }
        if let didIt = control(.didIt, \.didIt, shown: offersAction && !stuck && visibleWidth >= 260) {
            didIt.low = bounds.height < 28; didIt.title = readjustable ? "Reajustar" : "Lo hice"; didIt.setAccessibilityLabel(didIt.title + ": «\(item.title)»")
        }
        // Measured with only «Lo hice» there: the title never loses a letter to it.
        _ = control(.move, \.move, shown: false)
        if shows(.didIt, \.didIt) != nil, let text = moveLabel(whole: false), let whole = moveLabel(whole: true), let move {
            move.low = bounds.height < 28; move.title = text; move.toolTip = whole == text ? nil : whole; move.setAccessibilityLabel(whole + ": «\(item.title)»")
            move.isHidden = PlannerText.width(item.title, titleFont) + (statusMark == nil ? 0 : 18) + move.fittingWidth + 8 > titleWidth
        }
        _ = control(.extend, \.extend, shown: largePills); _ = control(.pause, \.pause, shown: pills); _ = control(.end, \.end, shown: pills)
        layoutControls()
    }
    /// Level with its name and its hours, that begin where the block does; in a box of one line, with it.
    private var rowMiddle: CGFloat { hoursBelow ? titleTop + (titleLine + PlannerText.subLine) / 2 : bounds.height / 2 }
    private func layoutControls() {
        func ready<View: NSView>(_ which: Control, _ path: KeyPath<PlannerItemView, View?>) -> View? { made.contains(which) ? self[keyPath: path] : nil }
        let play = ready(.play, \.play), didIt = ready(.didIt, \.didIt), move = ready(.move, \.move), extend = ready(.extend, \.extend), pause = ready(.pause, \.pause), end = ready(.end, \.end), join = ready(.join, \.join)
        join?.small = false
        let before = [countdown, play, pause, end, join].compactMap { $0 as NSView? }.map { ($0, $0.frame) }
        defer { clearLevel(from: before); for pill in [pause, end, extend, join, didIt].compactMap({ $0 }) { pill.ground(ink(under: pill.frame)) } }
        countdown?.isHidden = look != .running || item.countdown == nil || narrow || draft != nil && !large
        if let countdown, !countdown.isHidden {
            countdown.pausedSince = item.pausedSince
            countdown.large = large; countdown.worded = visibleWidth >= 640; countdown.small = bounds.height >= 44 ? PlannerText.middleCountdownFont : trailingFont; countdown.now = max(now, countdown.now); countdown.value = item.countdown
            let size = countdown.fittingSize
            countdown.frame = large ? NSRect(x: visibleWidth - 16 - size.width, y: 9, width: size.width, height: 38)
                : NSRect(x: visibleWidth - textInset - size.width, y: rowMiddle - size.height / 2, width: size.width, height: size.height)
        }
        pause?.title = item.paused ? "Seguir" : "Pausar"
        if let pause, let end {
            let height: CGFloat = large ? 32 : min(26, bounds.height - 4)
            var right = large && !beside ? visibleWidth - 12 : (countdown.map { $0.isHidden ? visibleWidth - textInset : $0.frame.minX } ?? 0) - 16
            let top = large ? (beside ? 12 : 54) : rowMiddle - height / 2
            for pill in [end, pause, extend].compactMap({ $0 }) {
                pill.compact = !large; pill.small = false
                let width = pill.fittingWidth
                pill.frame = NSRect(x: right - width, y: top, width: width, height: height); right -= width + 6
            }
        }
        let hit = PlannerStartButton.hit, middle = titleTop + titleLine / 2
        let right = trailingLeft < visibleWidth - textInset ? trailingLeft - 10 : visibleWidth - max(4, textInset - 6)
        let disc = min(PlannerStartButton.disc, max(12, bounds.height - 6))
        // Clear of the outline above it, where the title is close to the top.
        play?.frame = NSRect(x: right - hit, y: (oneLine ? middle : max(middle, disc / 2 + border + 2)) - hit / 2, width: hit, height: hit)
        if playAtFoot, let play { play.frame.origin.y = bounds.height - hit - 2 }
        play?.discSize = disc
        // In half an hour they stay inside the outline; in a quarter, as tall as the system draws the lowest one.
        let tall = max(PlannerPill.lowHeight, min(24, bounds.height - 4))
        // At the edge when no hours are beside it: the title keeps its air.
        if let didIt { didIt.frame = NSRect(x: trailingLeft - (trailingLeft < visibleWidth - textInset ? 16 : 0) - didIt.fittingWidth, y: middle - tall / 2, width: didIt.fittingWidth, height: tall) }
        if let move, let didIt { move.frame = NSRect(x: didIt.frame.minX - 8 - move.fittingWidth, y: didIt.frame.minY, width: move.fittingWidth, height: tall) }
        if let join {
            // At the left of whatever the title row already holds.
            let row = [play, didIt, move, largePills ? (beside ? extend : nil) : smallPills ? pause : nil].compactMap { $0 as NSView? }.filter { !$0.isHidden }.map(\.frame.minX).min()
            let edge = row.map { $0 - 8 } ?? (trailingLeft < visibleWidth - textInset ? trailingLeft - 14 : visibleWidth - max(4, textInset - 6))
            join.frame = NSRect(x: edge - join.fittingWidth, y: middle - tall / 2, width: join.fittingWidth, height: tall)
        }
    }
    /// The ink of the work under a control; nil on the block's own black.
    private func ink(under frame: NSRect) -> NSColor? {
        worked.contains { $0.minY <= frame.midY && $0.maxY >= frame.midY } ? PlannerPalette.ink(on: hour(frame.midY), strength: strength) : nil
    }
    /// On a running block of one row, its small time and its controls step aside with the title: the level never cuts them.
    private func clearLevel(from before: [(view: NSView, frame: NSRect)]) {
        guard look == .running, !large else { return }
        let shift = settledShifts(restingLines).first ?? 0
        for (view, old) in before where !view.isHidden {
            var frame = view.frame; frame.origin.y += shift
            func crossed(_ frame: NSRect) -> ClosedRange<CGFloat>? { edges.first { frame.minY < $0.upperBound - 0.5 && frame.maxY > $0.lowerBound + 0.5 } }
            if let pill = view as? PlannerPill, let edge = crossed(frame) {
                // The system's small one, at the side of the edge the title took, or at the other if it has more room. In the
                // lowest box it may lean on the edge a little; its words never do.
                let over = edge.lowerBound - 1, under = bounds.height - 1 - edge.upperBound, above = frame.midY <= (edge.lowerBound + edge.upperBound) / 2
                let tall = pill.low ? PlannerPill.lowHeight : PlannerPill.smallHeight
                pill.small = true; frame.size.height = tall
                let up = above ? over >= min(tall, under) : over > under && under < tall
                frame.origin.y = up ? edge.lowerBound - tall : edge.upperBound
            }
            // Never out of its box, however little room the level leaves.
            if view is PlannerPill { frame.origin.y = max(1, min(frame.minY, bounds.height - 1 - frame.height)) }
            view.frame = frame
            if old.width > 0, old.minY != frame.minY { Motion.move(view, from: NSRect(x: frame.minX, y: old.minY, width: frame.width, height: frame.height)) }
        }
    }
    /// One second went by: only the countdown draws again.
    func tick(_ now: Date) {
        guard let countdown, !countdown.isHidden, countdown.now != now else { return }
        countdown.now = now
        if abs(countdown.fittingSize.width - countdown.frame.width) >= 1 { layoutControls() }
    }

    func refresh() {
        frame = placement.frame
        alphaValue = item.dimmed ? 0.35 : 1
        let full = PlannerText.full(item, now: now, calendar: calendar)
        let origin = [item.source, item.project, item.account].compactMap { $0 }.joined(separator: PlannerText.separator)
        toolTip = ([full, item.syncLabel, origin.isEmpty || item.kind == .session ? nil : origin, PlannerText.pauses(item, calendar)]
                   + item.parts.map(PlannerBands.help))
            .compactMap { $0 }.joined(separator: "\n")
        setAccessibilityLabel(PlannerText.accessibility(item, now: now, calendar: calendar))
        setAccessibilityRole(item.kind == .block ? .button : .group)
        setAccessibilityCustomActions(actions)
        refreshControls()
        fillUp(); follow()
        glow()
        needsDisplay = true
    }
    /// The running block's glow in the sky's colour now: the layer's own shadow, never painted again each minute (a painted one
    /// kept 24 MB of blurred masks).
    private func glow() {
        guard look == .running else { if shadow != nil { shadow = nil }; return }
        let glow = NSShadow(); glow.shadowOffset = NSSize(width: 0, height: -12); glow.shadowBlurRadius = 23
        glow.shadowColor = PlannerPalette.sky(DayColor.hour(of: now, calendar: calendar), 0.3)
        wantsLayer = true; shadow = glow
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: min(radius, bounds.width / 2), cornerHeight: min(radius, bounds.height / 2), transform: nil)
    }
    private var actions: [NSAccessibilityCustomAction] {
        func action(_ name: String, _ run: @escaping (PlannerItemView) -> Void) -> NSAccessibilityCustomAction {
            NSAccessibilityCustomAction(name: name) { [weak self] in guard let self else { return false }; run(self); return true }
        }
        var list: [NSAccessibilityCustomAction] = []
        if let link = item.joinURL { list.append(action("Unirse") { $0.onJoin(link) }) }
        if startable, item.end > now { list.append(action(PlannerStartButton.startLabel) { $0.start() }) }
        if finishable {
            list += [action(PlannerStartButton.finishLabel) { $0.finish() }, action(item.paused ? "Seguir" : "Pausar") { $0.onPause($0.item.id) },
                     action("Alargar 15 minutos") { $0.onExtend($0.item.id) }]
        }
        if resumable { list.append(action(PlannerStartButton.resumeLabel) { $0.resume() }) }
        if canClaim { list.append(action("Lo hice") { $0.onDidIt($0.item.id) }) }
        if let text = moveLabel(whole: true) { list.append(action(text) { $0.moveLater() }) }
        if readjustable { list.append(action("Reajustar") { $0.onReadjust($0.item.id) }) }
        if item.kind == .block, item.editable || item.active {
            for part in item.parts { list.append(action((part.done ? "Desmarcar " : "Completar ") + part.title) { $0.onPart(part.id, part.done) }) }
        }
        return list
    }
    /// The same as a click: a block or an event opens its card (never starts, finishes or resumes it; those are its
    /// custom actions).
    override func accessibilityPerformPress() -> Bool {
        if item.kind == .block || item.kind == .event { onOpen(item.id); return true }
        return false
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point); return hit === self ? nil : hit
    }

    // MARK: text, and how it steps aside for the level

    struct Line: Equatable {
        enum Role: Equatable { case title, sub, part(String, done: Bool) }
        var text: String, role: Role, font: NSFont, x: CGFloat, top: CGFloat, height: CGFloat
        var isPart: Bool { if case .part = role { return true }; return false }
    }
    /// The second line: the project (or the tasks it holds, when their rows do not fit).
    var secondLine: String? {
        guard draft == nil, !stuck else { return nil }
        // In the week, what the title leaves free says the hours, whole or not at all.
        if narrow {
            let text = changing || look == .running ? PlannerText.range(item, calendar) : hours
            let fitting = text.flatMap { text in [text, text.replacingOccurrences(of: " – ", with: "–"), look == .done ? text : startText].first { PlannerText.width($0, PlannerText.subFont) <= textWidth } }
            return fitting.map { withProject($0, textWidth) } ?? (changing ? text : nil)
        }
        if hoursBelow { return withProject([said, item.parts.isEmpty ? nil : item.parts.count == 1 ? "1 tarea" : "\(item.parts.count) tareas"].compactMap { $0 }.joined(separator: PlannerText.separator), titleWidth) }
        guard item.kind == .block else { return nil }
        if !item.parts.isEmpty, bandLayout == nil {
            return PlannerText.activeLine(item, width: titleWidth, font: PlannerText.subFont) ?? item.parts.map(\.title).joined(separator: PlannerText.separator)
        }
        return item.project ?? item.source ?? (item.parts.isEmpty ? item.subtitle : nil)
    }
    /// One line, in the week: the hour it begins and then the title, only where it is all read. Where there are more, the hours go under it: always there.
    private var hourFirst: Bool {
        narrow && oneLine && draft == nil && !stuck && PlannerText.width(startText, startFont) + 5 + PlannerText.width(item.title, titleFont) <= titleWidth - (statusMark == nil ? 0 : 18)
    }
    private var startFont: NSFont { titleFont == PlannerText.lowFont ? PlannerText.lowSubFont : PlannerText.subFont }
    /// Every line where it belongs, before stepping aside.
    var restingLines: [Line] {
        var lines: [Line] = [], top = titleTop
        let x = textInset + (statusMark == nil ? 0 : 18)
        let layout = bandLayout
        let bottom = textBottom
        let room = max(1, titleWidth - (x - textInset))
        // No room under the title: the running block names the task it is on beside it, while the whole title fits.
        if oneLine || layout == nil && top + titleLine + PlannerText.subLine > bottom, draft == nil, !item.parts.isEmpty {
            let font = titleFont == PlannerText.titleFont ? PlannerText.bandActiveFont : titleFont, left = PlannerText.width(item.title, titleFont) + 10
            if let task = PlannerText.activeLine(item, width: room - left, font: font) {
                return [Line(text: item.title, role: .title, font: titleFont, x: x, top: top, height: titleLine),
                        Line(text: task, role: .title, font: font, x: x + left, top: top, height: titleLine)]
            }
        }
        // The week wraps a title over the lines it has; the day keeps it in one, or two when its hours already went under it.
        let rows = narrow && layout == nil && !oneLine && draft == nil ? max(1, Int((bottom - top - (changing ? PlannerText.subLine : 0)) / titleLine))
            : hoursBelow && layout == nil && !(large && !beside) ? max(1, min(2, Int((bottom - top - PlannerText.subLine) / titleLine))) : 1
        let shown = draft != nil && oneLine ? draftTitleRoom : room
        let titles = rows == 1 ? [PlannerText.compactTitle(item.title, width: shown, font: titleFont)]
            : PlannerText.wrap(item.title, width: shown, font: titleFont, maxLines: rows)
        if hourFirst {
            return [Line(text: startText, role: .sub, font: startFont, x: x, top: top, height: titleLine),
                    Line(text: item.title, role: .title, font: titleFont, x: x + PlannerText.width(startText, startFont) + 5, top: top, height: titleLine)]
        }
        for title in titles { lines.append(Line(text: title, role: .title, font: titleFont, x: x, top: top, height: titleLine)); top += titleLine }
        if oneLine {
            // One line: when it is goes after its name, and gives way to it.
            let after = x + PlannerText.width(item.title, titleFont) + 10
            if !narrow, draft == nil, !stuck, after + PlannerText.width(said, trailingFont) <= textInset + titleWidth { lines.append(Line(text: withProject(said, textInset + titleWidth - after, trailingFont), role: .sub, font: trailingFont, x: after, top: top - titleLine, height: titleLine)) }
            return lines
        }
        if let layout {
            if let sub = layout.subTop, let text = narrow ? secondLine : withProject(said, titleWidth) {
                lines.append(Line(text: PlannerText.ellipsized(text, width: narrow ? textWidth : titleWidth, font: PlannerText.subFont), role: .sub, font: PlannerText.subFont, x: textInset, top: sub, height: PlannerText.subLine))
            }
            let inline = layout.bands.moreRect == nil ? layout.bands.more : 0
            for (index, band) in layout.bands.bands.enumerated() {
                let focused = band.part.active && item.active, font = focused ? PlannerText.bandActiveFont : PlannerText.bandFont
                let more = inline > 0 && index == layout.bands.bands.count - 1 ? "  +\(inline)" : ""
                let left = band.rect.minX + 27, width = rowRight(band.rect) - left - PlannerText.width(more, font)
                lines.append(Line(text: PlannerText.ellipsized(band.part.title, width: max(1, width), font: font) + more, role: .part(band.part.id, done: band.part.done),
                                  font: font, x: left, top: band.rect.minY, height: band.rect.height))
            }
            if let rect = layout.bands.moreRect, layout.bands.more > 0 {
                lines.append(Line(text: "+\(layout.bands.more) " + (layout.bands.more == 1 ? "tarea" : "tareas"), role: .sub, font: PlannerText.subFont, x: rect.minX, top: rect.minY, height: rect.height))
            }
        } else if let text = secondLine, top + PlannerText.subLine <= bottom, !narrow || edges.isEmpty || (look == .running ? top + PlannerText.subLine + 14 <= bounds.height - 3 : clears(lines + [Line(text: text, role: .sub, font: PlannerText.subFont, x: textInset, top: top, height: PlannerText.subLine)])) {
            lines.append(Line(text: PlannerText.ellipsized(text, width: max(titleWidth, min(textWidth, rowRight(NSRect(x: 0, y: top, width: 1, height: PlannerText.subLine)) - textInset)), font: PlannerText.subFont),
                              role: .sub, font: PlannerText.subFont, x: textInset, top: top, height: PlannerText.subLine))
            // The week has no room for it beside the hours, but often a line to spare under them: not where the colour ends inside, for the others step aside into it.
            top += PlannerText.subLine
            if narrow, !changing, draft == nil, edges.isEmpty, let whose, !text.hasSuffix(whose), top + PlannerText.subLine <= bottom, PlannerText.width(whose, PlannerText.subFont) <= textWidth {
                lines.append(Line(text: whose, role: .sub, font: PlannerText.subFont, x: textInset, top: top, height: PlannerText.subLine))
            }
        }
        return lines
    }
    /// Where a row of text must end: before the pills and the big countdown beside it.
    private func rowRight(_ row: NSRect) -> CGFloat {
        var right = visibleWidth - textInset
        guard large else {
            // Its time and its buttons are at its right: every row ends before them.
            guard look == .running, !narrow else { return right }
            return min(right, ([countdown, shows(.pause, \.pause), made.contains(.play) ? play : nil] as [NSView?]).compactMap { $0 }.filter { !$0.isHidden }.map { $0.frame.minX - 12 }.min() ?? right)
        }
        if let countdown, !countdown.isHidden, row.minY < countdown.frame.maxY { right = min(right, countdown.frame.minX - 12) }
        if let extend = shows(.extend, \.extend), row.minY < extend.frame.maxY { right = min(right, extend.frame.minX - 12) }
        return right
    }
    /// The edges a line must not straddle: where a fill begins or ends inside the box, and a short pause's cut.
    var edges: [ClosedRange<CGFloat>] {
        let fills = worked
        // Filling up, it passes over the words: they stay.
        guard rise == 1, let first = fills.first, let last = fills.last else { return [] }
        var edges: [ClosedRange<CGFloat>] = []
        if first.minY > 1 { edges.append(first.minY...first.minY) }
        for (a, b) in zip(fills, fills.dropFirst()) {
            if b.minY - a.maxY < 20 { edges.append(a.maxY...max(a.maxY, b.minY)) } else { edges += [a.maxY...a.maxY, b.minY...b.minY] }
        }
        if last.maxY < bounds.height - 1 { edges.append(last.maxY...last.maxY) }
        return edges
    }
    /// How far each line steps aside so the level never cuts it: the line it meets and those under it go down with it, up
    /// to 14 pt; from there that line jumps over it.
    static func aside(_ lines: [(top: CGFloat, height: CGFloat)], edges: [ClosedRange<CGFloat>], bottom: CGFloat) -> [CGFloat] {
        var tops = lines.map(\.top)
        for edge in edges {
            guard let index = lines.indices.first(where: { tops[$0] < edge.upperBound - 0.5 && tops[$0] + lines[$0].height > edge.lowerBound + 0.5 }) else { continue }
            let down = edge.upperBound - tops[index], up = tops[index] + lines[index].height - edge.lowerBound
            let room = bottom - (tops[lines.count - 1] + lines[lines.count - 1].height)
            let above = index > 0 ? tops[index - 1] + lines[index - 1].height : 0
            func descend() { for later in index..<lines.count { tops[later] += down } }
            if down <= min(14 + edge.upperBound - edge.lowerBound, room) { descend() }
            else if tops[index] - up >= above - 5 { tops[index] -= up }
            else if down <= room { descend() }
        }
        return zip(tops, lines).map { $0 - $1.top }
    }
    private var shifts: [CGFloat] = [], shiftClock = MotionClock()
    private func settledShifts(_ lines: [Line]) -> [CGFloat] {
        // A task's row carries 2 pt of air at each side of its words. A title alone may lean on the outline: the air is in its line.
        // The hour a title begins with goes where the title goes.
        let led = lines.count > 1 && lines[0].role == .sub, words = led ? Array(lines.dropFirst()) : lines
        let shifts = Self.aside(words.map { $0.isPart ? ($0.top + 2, $0.height - 4) : ($0.top, $0.height) }, edges: edges, bottom: bounds.height + (Set(words.map(\.top)).count == 1 ? 1 : -3))
        var all = led ? [shifts[0]] + shifts : shifts
        // And so does what shares its row.
        for i in lines.indices.dropFirst() where lines[i].top == lines[i - 1].top { all[i] = all[i - 1] }
        for i in lines.indices where lines[i].isPart { all[i] = 0 }
        return all
    }
    /// Stepping aside, no edge of the colour cuts one of these. In a low block of the week, with its name in two lines, the hours leave them no room for it:
    /// then they are not said. In the one that runs it is decided once, by the room to step aside, or they would come and go as it advances.
    private func clears(_ lines: [Line]) -> Bool {
        let cuts = edges
        return zip(lines, settledShifts(lines)).allSatisfy { line, shift in cuts.allSatisfy { line.top + shift + line.height <= $0.lowerBound + 0.6 || line.top + shift >= $0.upperBound - 0.6 } }
    }
    /// The lines glide to their new place when the level reaches one (the spring of «Movimiento»; at once with «Reducir movimiento»).
    private func follow() {
        let goal = settledShifts(restingLines), from = shifts
        guard goal != from, !shiftClock.running else { if !shiftClock.running { shifts = goal }; return }
        guard goal.count == from.count, look == .running, Motion.canAnimate(self) else { shifts = goal; return }
        shiftClock.start(for: self, frame: { [weak self] time in
            guard let self else { return false }
            let step = CGFloat(MotionSpring.smooth.value(at: time))
            shifts = zip(from, goal).map { $0 + ($1 - $0) * step }; needsDisplay = true
            return time < MotionSpring.smooth.settlingDuration
        }, stop: { [weak self] in guard let self else { return }; shifts = settledShifts(restingLines); needsDisplay = true })
    }
    /// The lines as drawn now.
    var lines: [Line] { settled(restingLines) }
    private func settled(_ resting: [Line]) -> [Line] {
        let moved = shifts.count == resting.count ? shifts : settledShifts(resting)
        return zip(resting, moved).map { line, shift in var line = line; line.top += shift; return line }
    }
    /// The task whose circle is under `point`.
    func part(at point: NSPoint) -> (id: String, done: Bool)? {
        for line in lines {
            if case let .part(id, done) = line.role, NSRect(x: line.x - 31, y: line.top, width: 28, height: line.height).contains(point) { return (id, done) }
        }
        return nil
    }
    var statusMark: String? { item.stale || clashes ? "!" : item.writeStatus?.mark }

    // MARK: tasks

    struct BandLayout {
        var titleTop: CGFloat, subTop: CGFloat?, area: NSRect, bands: PlannerBands
    }
    /// Where a block with tasks draws them: its title, its project when every row still fits under it, and the rows (with
    /// the draft's row while a task is typed into it). nil when the box is too short for one row under its title.
    var bandLayout: BandLayout? {
        guard item.kind == .block, !item.parts.isEmpty || draft != nil, !oneLine, !narrow || visibleWidth >= 90 else { return nil }
        // Under the hours and the buttons of the one that runs, never among them.
        let line = PlannerText.subLine, first = large ? max(head - (beside ? 0 : line), titleTop + titleLine) - (beside ? line : 0) : titleTop + titleLine
        let roomy = bounds.height - 8, tight = bounds.height - 1.5
        // When it is goes before any task: without room for both, the tasks are only counted. Not while one is typed.
        let said: CGFloat = narrow && secondLine == nil || draft != nil || (large && !beside) ? 0 : line
        guard tight - first - 1 - said >= PlannerBands.compactRow else { return nil }
        let slots = item.parts.count + (draft != nil ? 1 : 0), named = !narrow || draft == nil && secondLine != nil
        func air(_ compact: Bool) -> CGFloat { compact ? 1 : 5 }
        func room(_ sub: Bool, _ compact: Bool) -> CGFloat { (compact ? tight : roomy) - first - air(compact) - (sub ? line : 0) }
        func all(_ sub: Bool, _ compact: Bool) -> Bool {
            (!sub || named) && PlannerBands.height(slots, row: compact ? PlannerBands.compactRow : PlannerBands.row,
                gap: compact ? PlannerBands.compactGap : PlannerBands.gap) <= room(sub, compact)
        }
        // The hours before anything but the rows, and every row at its full height before tighter ones.
        let (sub, compact) = ((named ? [(true, false), (true, true)] : []) + (named && draft == nil ? [] : [(false, false), (false, true)])).first { all($0.0, $0.1) } ?? (named && (!narrow || room(true, true) >= PlannerBands.compactRow), true)
        let top = first + air(compact) + (sub ? line : 0)
        let area = NSRect(x: textInset, y: top, width: max(1, visibleWidth - 2 * textInset), height: (compact ? tight : roomy) - top)
        return BandLayout(titleTop: titleTop, subTop: sub ? titleTop + titleLine : nil, area: area,
                          bands: PlannerBands.layout(item.parts, in: area, draft: draft != nil, compact: compact))
    }
    /// A task being added to this block: its minutes, and whether it already takes its title (false while dragged).
    struct Draft: Equatable { var minutes: Int, editing: Bool }
    var draft: Draft? { didSet { if draft != oldValue { refreshControls(); follow(); needsDisplay = true } } }
    /// The draft's row in the box: in the list when the box has one; otherwise it is typed in place of the second
    /// line (under the title in a box of two lines, beside the title in a one-row box), never over the title.
    var draftRow: NSRect? {
        guard draft != nil else { return nil }
        if let row = bandLayout?.bands.draftRect { return row }
        if oneLine {
            let left = textInset + draftTitleRoom + 6
            return NSRect(x: left, y: border + 1, width: max(1, visibleWidth - border - 3 - left), height: max(1, bounds.height - 2 * border - 2))
        }
        let top = titleTop + titleLine + 1
        return NSRect(x: textInset - 5, y: top, width: max(1, visibleWidth - 2 * (textInset - 5)), height: max(1, min(PlannerBands.row, bounds.height - border - 2 - top)))
    }
    /// The title's room in a one-row box while a task is typed beside it: its whole width up to 40 % of the line.
    var draftTitleRoom: CGFloat { min(PlannerText.width(item.title, titleFont), max(40, textWidth * 0.4)) }
    /// Inside the draft's row: the title field and «↵ añadir tarea · esc cancelar» at the right, only while the field
    /// keeps at least 64 px.
    func draftParts(hint: CGFloat) -> (field: NSRect, minutes: NSRect?, hint: NSRect?)? {
        guard let row = draftRow, let draft else { return nil }
        var right = row.maxX - 8
        let fieldLeft = row.minX + 7
        var hintRect: NSRect?
        if draft.editing, right - hint - 8 - fieldLeft >= 64 {
            hintRect = NSRect(x: right - hint, y: row.minY, width: hint, height: row.height); right -= hint + 8
        }
        let height = min(row.height, PlannerText.titleLine + 2)
        let field = NSRect(x: fieldLeft, y: row.minY + (row.height - height) / 2, width: max(1, right - fieldLeft), height: height)
        return (field, nil, hintRect)
    }

    // MARK: drawing

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(continuousRect: bounds, radius: radius), fills = worked
        switch look {
        case .event:
            palette.soft.setFill(); shape.fill()
            if item.stale { outline { $0.setLineDash([4.5, 3], count: 2, phase: 0); palette.unmeasured.setStroke(); $0.stroke() } }
        // One tone, that of the hour it begins: at noon the way from blue to yellow was read as brown.
        case .planned: palette.planned(at: placement.topHour + 0.1).setFill(); shape.fill(); tint(shape); outline { titleColor.setStroke(); $0.stroke() }
        case .running: (waiting ? palette.planned(at: placement.topHour + 0.1) : palette.runningGround).setFill(); shape.fill(); skyOutline()
        case .unmeasured: palette.background.setFill(); shape.fill(); outline { palette.unmeasured.setStroke(); $0.stroke() }
        case .done:
            // Its hours after the work stopped are free again: nothing is drawn there.
            if fills.isEmpty { palette.background.setFill(); shape.fill(); outline { palette.unmeasured.setStroke(); $0.stroke() } }
        }
        // The calendar insets every rectangle. Cover the whole gap between adjacent work spans,
        // including their margins, with a single quiet tint behind the measured work.
        if let first = placement.pauses.first, let last = placement.pauses.last {
            let start = min(fills.first?.maxY ?? bounds.height, first.rect.minY - placement.frame.minY)
            let end = max(last.rect.maxY - placement.frame.minY, fills.last?.minY ?? 0)
            let rect = NSRect(x: 0, y: start, width: bounds.width, height: max(0, end - start))
            NSGraphicsContext.saveGraphicsState(); shape.addClip()
            PlannerPalette.fillSky(NSBezierPath(rect: rect), in: rect, from: hour(rect.minY), to: hour(rect.maxY), strength: look == .done ? 0.22 : 0.34)
            NSGraphicsContext.restoreGraphicsState()
        }
        if !fills.isEmpty {
            NSGraphicsContext.saveGraphicsState(); shape.addClip()
            for (index, rect) in fills.enumerated() {
                let last = index == fills.count - 1, open = last && look == .running && !item.paused
                let split = !placement.pauses.isEmpty
                let corners = PlannerCorners(top: split ? 0 : index == 0 ? radius : 5, bottom: open || split ? 0 : last ? radius : 5)
                PlannerPalette.fillSky(corners.path(rect), in: rect, from: hour(rect.minY), to: hour(rect.maxY), strength: strength)
                if look == .running, index == 0 { PlannerPalette.highlight(rect, corners) }
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        if selected { outline { palette.foreground.setStroke(); $0.stroke() } }
        if showsGrip {
            let bar = NSRect(x: bounds.midX - 14, y: bounds.maxY - 7, width: 28, height: 4)
            (fills.contains { $0.contains(NSPoint(x: bar.midX, y: bar.midY)) } ? PlannerPalette.ink(on: hour(bar.midY), strength: strength) : palette.foreground).setFill()
            NSBezierPath(continuousRect: bar, radius: 2).fill()
        }
        // Each word takes the ink of the ground under it, also where the level crosses the big countdown.
        let resting = restingLines, lines = settled(resting), shift = (lines.first?.top ?? 0) - (resting.first?.top ?? 0)
        PlannerItemView.twoTone(fills, in: bounds, ground: { drawText(lines, shift, on: false) }, sky: { drawText(lines, shift, on: true) })
        drawDraftRow()
    }
    /// What is done keeps its fill, not its strength: it is behind, and what runs is found first.
    private var strength: CGFloat { look == .done ? PlannerPalette.behind : 1 }
    /// Draws `ground` outside the fills and `sky` inside them.
    static func twoTone(_ fills: [NSRect], in bounds: NSRect, ground: () -> Void, sky: () -> Void) {
        guard !fills.isEmpty else { ground(); return }
        func clipped(_ path: NSBezierPath, _ draw: () -> Void) {
            NSGraphicsContext.saveGraphicsState(); path.addClip(); draw(); NSGraphicsContext.restoreGraphicsState()
        }
        let outside = NSBezierPath(rect: bounds), inside = NSBezierPath()
        for fill in fills { outside.append(NSBezierPath(rect: fill)); inside.append(NSBezierPath(rect: fill)) }
        outside.windingRule = .evenOdd
        clipped(outside, ground); clipped(inside, sky)
    }
    private func outline(_ stroke: (NSBezierPath) -> Void) {
        let path = NSBezierPath(continuousRect: bounds.insetBy(dx: border / 2, dy: border / 2), radius: radius - border / 2)
        path.lineWidth = border; stroke(path)
    }
    /// The planned block of the task the keyboard is on, in the list: its own hour behind it. Not the running one, where the fill is the time worked.
    private func tint(_ shape: NSBezierPath) { if related { PlannerPalette.sky(placement.topHour + 0.1, 0.24).setFill(); shape.fill() } }
    private func skyOutline() {
        let ring = NSBezierPath(continuousRect: bounds, radius: radius)
        ring.append(NSBezierPath(continuousRect: bounds.insetBy(dx: border, dy: border), radius: radius - border)); ring.windingRule = .evenOdd
        PlannerPalette.fillSky(ring, in: bounds, from: hour(0), to: hour(bounds.height))
    }
    var titleColor: NSColor {
        switch look {
        case .planned: PlannerPalette.planned(placement.topHour + 0.1)
        case .running, .done: palette.foreground
        // Someone else's, quiet; but what is still to come is read before what is over.
        case .event: item.end > now ? palette.foreground : palette.muted
        case .unmeasured: palette.muted
        }
    }
    var restColor: NSColor { look == .event || look == .unmeasured ? palette.muted : palette.foreground }
    private func drawText(_ lines: [Line], _ shift: CGFloat, on sky: Bool) {
        func color(_ y: CGFloat, _ rest: NSColor) -> NSColor { sky ? PlannerPalette.ink(on: hour(y), strength: strength) : rest }
        let middle = titleTop + titleLine / 2
        if let statusMark {
            let failed = item.writeStatus == .failed || item.stale || clashes
            PlannerText.draw(statusMark, x: textInset, top: titleTop + shift, height: titleLine, font: titleFont, color: failed && !sky ? palette.warning : color(middle, restColor))
        }
        for line in lines {
            let ink = color(line.top + line.height / 2, line.role == .title ? titleColor : restColor)
            if case let .part(_, done) = line.role { let size = min(17, line.height - 2); drawCheck(NSRect(x: line.x - 27, y: line.top + (line.height - size) / 2, width: size, height: size), done: done, ink: ink, on: sky) }
            PlannerText.draw(line.text, x: line.x, top: line.top, height: line.height, font: line.font, color: ink)
        }
        if let text = trailingShown {
            PlannerText.draw(text, x: visibleWidth - textInset - PlannerText.width(text, trailingFont), top: titleTop + shift, height: titleLine,
                             font: trailingFont, color: color(middle, restColor))
        }
    }
    private func drawCheck(_ box: NSRect, done: Bool, ink: NSColor, on sky: Bool) {
        let k = box.width / 22, circle = NSBezierPath(ovalIn: box.insetBy(dx: 1.5 * k, dy: 1.5 * k))
        circle.lineWidth = 1.75 * k; ink.setStroke()
        if done { ink.setFill(); circle.fill() }
        circle.stroke()
        guard done else { return }
        let tick = NSBezierPath(); tick.lineWidth = 2.2 * k; tick.lineCapStyle = .round; tick.lineJoinStyle = .round
        tick.move(to: NSPoint(x: box.minX + 6.8 * k, y: box.minY + 11.4 * k)); tick.line(to: NSPoint(x: box.minX + 9.7 * k, y: box.minY + 14.3 * k))
        tick.line(to: NSPoint(x: box.minX + 15.3 * k, y: box.minY + 8.3 * k))
        (sky ? PlannerPalette.sky(hour(box.midY)) : palette.background).blended(withFraction: sky ? 1 - strength : 0, of: Theme.black)?.setStroke(); tick.stroke()
    }
    /// The draft's row: a quiet ground, «Nueva tarea» until it is typed.
    private func drawDraftRow() {
        guard let row = draftRow, let draft else { return }
        palette.pill.setFill(); NSBezierPath(continuousRect: row, radius: 6).fill()
        if !draft.editing {
            let label = PlannerText.ellipsized("Nueva tarea", width: row.width - 14, font: PlannerText.subFont)
            PlannerText.draw(label, x: row.minX + 7, top: row.midY - PlannerText.subLine / 2, height: PlannerText.subLine, font: PlannerText.subFont, color: palette.foreground)
        }
    }

    // MARK: the flash when it closes

    /// How many times the block has flashed (checks).
    private(set) var flashes = 0
    /// The block just became worked time: a light crosses it and it swells 2 % for a moment.
    func flash() {
        flashes += 1
        guard Motion.canAnimate(self), let layer else { return }
        let sweep = CAGradientLayer(), clear = Theme.white.withAlphaComponent(0).cgColor
        sweep.frame = layer.bounds; sweep.colors = [clear, Theme.white.withAlphaComponent(0.75).cgColor, clear]
        sweep.locations = [0.2, 0.5, 0.8]; sweep.startPoint = CGPoint(x: 0, y: 0.45); sweep.endPoint = CGPoint(x: 1, y: 0.55)
        let holder = CALayer(); holder.frame = layer.bounds; holder.cornerRadius = radius; holder.masksToBounds = true; holder.addSublayer(sweep)
        layer.addSublayer(holder)
        let travel = CABasicAnimation(keyPath: "transform.translation.x")
        travel.fromValue = -bounds.width; travel.toValue = bounds.width; travel.duration = 0.9
        travel.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.2, 1)
        CATransaction.begin(); CATransaction.setCompletionBlock { holder.removeFromSuperlayer() }
        sweep.transform = CATransform3DMakeTranslation(bounds.width, 0, 0); sweep.add(travel, forKey: "flash")
        CATransaction.commit()
        let swell = CAKeyframeAnimation(keyPath: "transform"), middle = CGPoint(x: bounds.midX, y: bounds.midY)
        func scaled(_ k: CGFloat) -> CATransform3D {
            CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(middle.x, middle.y, 0), k, k, 1), -middle.x, -middle.y, 0)
        }
        swell.values = [scaled(1), scaled(1.022), scaled(1)]; swell.keyTimes = [0, 0.3, 1]; swell.duration = 0.7
        swell.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        layer.add(swell, forKey: "flash")
        Motion.track(layer, key: "flash")
    }
}

/// The small actions on a block (+15 min · Pausar · Terminar, «Lo hice», «Mover a 17:00», «Unirse»): the system's buttons, which never take
/// the keyboard from the calendar (its own keys and VoiceOver actions do the same).
final class PlannerPill: SpokenButton {
    enum Style { case quiet, bright, bare }
    let style: Style
    var handler: () -> Void = {}
    /// Beside the title of a lower block.
    var compact = false { didSet { if compact != oldValue { resize() } } }
    /// In a block of half an hour.
    var low = false { didSet { if low != oldValue { resize() } } }
    /// Where the level leaves no room for the regular one, which is drawn 24 pt tall whatever its frame says.
    var small = false { didSet { if small != oldValue { resize() } } }
    /// As the system draws them.
    static let smallHeight: CGFloat = 20, lowHeight: CGFloat = 16
    override var title: String { didSet { if title != oldValue { setAccessibilityLabel(title) } } }
    init(_ title: String, style: Style) {
        self.style = style
        super.init(frame: .zero)
        self.title = title
        bezelStyle = .push; borderShape = .capsule; target = self; action = #selector(invoke)
        if style == .bright { bezelColor = PlannerPalette().foreground; tintProminence = .primary }
        setAccessibilityLabel(title); resize()
    }
    required init?(coder: NSCoder) { fatalError() }
    private func resize() {
        controlSize = low ? .mini : small ? .small : compact || style == .bare ? .regular : .large
        font = .systemFont(ofSize: low ? 11 : NSFont.systemFontSize(for: controlSize), weight: .medium)
    }
    override var acceptsFirstResponder: Bool { false }
    @objc func invoke() { handler() }
    /// Over the light hours of the work it is the system's light button: its white words were lost there («Terminar»'s
    /// too, once the window is not the active one).
    func ground(_ ink: NSColor?) {
        let light = ink == Theme.black
        if light != (appearance != nil) { appearance = light ? NSAppearance(named: .aqua) : nil }
    }
    var fittingWidth: CGFloat { ceil(intrinsicContentSize.width) }
}

/// The time left of the running block, the only thing on the calendar that changes every second. Its digits take the ink
/// of the ground under them as the level goes by.
final class PlannerCountdownView: NSView {
    var pausedSince: Date? { didSet { if pausedSince != oldValue { needsDisplay = true } } }
    var value: PlannerCountdown? { didSet { if value != oldValue { needsDisplay = true } } }
    var now = Date.distantPast { didSet { if now != oldValue { needsDisplay = true } } }
    var large = false { didSet { if large != oldValue { needsDisplay = true } } }
    var text: String {
        if let pausedSince {
            let seconds = Int(max(0, now.timeIntervalSince(pausedSince)))
            let tail = String(format: "%02d:%02d", seconds / 60 % 60, seconds % 60)
            return seconds >= 3600 ? "\(seconds / 3600):" + tail : tail
        }
        guard let value else { return "" }
        let left = switch value { case let .running(end): end.timeIntervalSince(now); case let .paused(left): left }
        // The big one counts the seconds; the other says it as it is said: «quedan 19 min».
        return worded && !large && left > 60 ? PlannerText.duration(Int((left / 60).rounded(.up))) : value.text(at: now)
    }
    var small = PlannerText.subFont
    var font: NSFont { large ? PlannerText.countdownFont : small }
    override var isFlipped: Bool { true }
    /// «quedan»: alone, «19:00» was read as an hour of the clock. Its room is kept also when it is not said, or the buttons would move under the pointer.
    var worded = false { didSet { if worded != oldValue { needsDisplay = true } } }
    private var word: String { pausedSince == nil ? "quedan" : "En pausa ·" }
    /// «1 h» is half as wide as «59 min»: the room is that of the widest, for the same reason.
    private static func widest(_ font: NSFont) -> CGFloat { max(PlannerText.width("59 min", font), PlannerText.width("1 h 44", font)) }
    private var wordWidth: CGFloat { worded && value != nil ? PlannerText.width("En pausa ·", PlannerText.subFont) + 7 : 0 }
    override var fittingSize: NSSize { NSSize(width: wordWidth + max(PlannerText.width(text, font), worded && !large ? Self.widest(font) : 0) + 1, height: large ? 38 : small == PlannerText.middleCountdownFont ? 30 : PlannerText.titleLine) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let block = superview as? PlannerItemView else { return }
        func draw(_ color: NSColor) {
            PlannerText.draw(text, x: bounds.width - PlannerText.width(text, font), top: 0, height: bounds.height, font: font, color: color)
            guard wordWidth > 0, !text.hasPrefix("+") else { return }
            // On the same line of writing as the digits.
            let base = (bounds.height - (font.ascender - font.descender + font.leading)) / 2 + font.ascender
            (word as NSString).draw(at: NSPoint(x: bounds.width - PlannerText.width(text, font) - PlannerText.width(word, PlannerText.subFont) - 7, y: base - PlannerText.subFont.ascender), withAttributes: [.font: PlannerText.subFont, .foregroundColor: color])
        }
        let fills = block.worked.map { convert($0, from: block).intersection(bounds) }.filter { $0.height > 0 }
        PlannerItemView.twoTone(fills, in: bounds, ground: { draw(block.palette.foreground) }, sky: { draw(PlannerPalette.ink(on: block.hour(frame.midY))) })
    }
}

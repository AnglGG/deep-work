import DayDomain
import PhoneCore
import SwiftUI

/// One block. Done is filled, planned is an outline, running fills from the top.
struct BlockView: View {
    @Environment(DayModel.self) private var model
    @Environment(\.openURL) private var open
    var block: Block
    var width: CGFloat, height: CGFloat, scale: CGFloat, hour: CGFloat
    /// It shares its hours with another: what goes beside the title goes under it.
    var narrow = false
    /// The empty room over and under it, before another block.
    var free: (up: CGFloat, down: CGFloat) = (.infinity, .infinity)
    var scroll: ScrollHandle
    /// What the finger is doing: moving, or stretching the lower edge.
    @State private var correcting: WorkStretch?
    @State private var editing: WorkStretch?
    private var measured: [WorkStretch] { block.work?.stretches ?? [] }
    private func owner(_ part: WorkStretch) -> String? {
        model.saved.blocks.first { $0.work?.stretches?.contains(part) == true }?.id
    }
    @State private var stretching = false
    @State private var wanted: Date?
    /// How tall the title and the line under it come out.
    @State private var tall: (title: CGFloat?, line: CGFloat?)

    private var now: Date { model.now }
    private var phase: Phase { block.phase(at: now) }
    private var live: Bool { phase == .running || phase == .paused }
    private var held: Bool { model.held == block.id }
    private var from: Double { block.start.hour }
    private var end: Date { block.projectedEnd(at: now) }
    private var to: Double { from + end.timeIntervalSince(block.start) / 3600 }
    /// Height in the prototype's points: what fits does not depend on the text size.
    private var room: CGFloat { height / scale }
    /// One line: the title, and after it when.
    private var tight: Bool { room < 40 }
    private var big: Bool { live && room > 108 && !narrow }
    /// While it runs, its name, its hours, the time left and its buttons have a place of their own. Colour is only for the time gone by: until that is
    /// as much as this place takes, it keeps the soft tint of what is planned; then it fills at once, and the level goes on under it.
    /// By construction it crosses none of them, and never says more than what was worked. A block with no more height than that is all of its colour, and the time left says how far it is.
    private static let head: CGFloat = 92
    /// How much of its colour what is done keeps.
    private static let behind = 0.5
    private var headed: Bool { big && !stacked }
    private var stepTop: CGFloat { headed ? Self.head + 2 : 59 }
    /// With height to spare, a long title is read whole.
    private var wraps: Bool { (!live || narrow || small) && steps.isEmpty && room > 76 + foot }
    /// An hour that runs keeps little for its name, between the edge and the time left: a long one takes both lines, before its hours.
    private var doubled: Bool { small && !under && !wraps && wide(block.title, 16) > width - 28 - smallWidth }
    /// With very large text the countdown goes under the title instead of beside it.
    private var stacked: Bool { big && large }
    /// Very large text: a name is never cut. It takes the lines there is room for, before anything else, and only then it gets smaller.
    private var large: Bool { scale > 1.4 }
    private var wordsRoom: CGFloat { max(18 * scale, height - (tight ? 4 : beside ? 10 : 14) * scale - (big ? max(0, room - 58) : beside ? 0 : below ? 26 : feet ? foot : 0) * scale) }
    private var showsLine: Bool { !line.isEmpty && !doubled && !beside && !stacked && room >= (large && !live ? 84 + foot : 40) }
    /// Its tasks that still exist: one deleted leaves its name in the block.
    private var found: [TaskEntry] { block.tasks.compactMap { model.agenda.task($0) } }
    private var steps: [TaskEntry] {
        guard live || phase == .done, room > 150, !block.tasks.isEmpty else { return [] }
        return Array(found.prefix(max(0, Int((room - stepTop - 8 - (feet ? foot : 0)) / 34))))
    }
    private var corners: CGFloat { room < 34 ? 10 : 16 }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: corners, style: .continuous) }

    private var strength: Double { phase == .done ? Self.behind : phase == .paused ? 0.88 : 1 }
    private var hasBreaks: Bool { block.work?.pauses.isEmpty == false }
    private var breaks: [(top: CGFloat, bottom: CGFloat)] {
        (block.work?.pauses ?? []).compactMap { pause in
            let top = max(0, pause.start.timeIntervalSince(block.start) / 3600 * hour)
            let bottom = min(height, (pause.end ?? now).timeIntervalSince(block.start) / 3600 * hour)
            return bottom > top ? (top, max(top + 3, bottom)) : nil
        }
    }

    var body: some View {
        let real: [(top: CGFloat, bottom: CGFloat)] = block.worked(at: now).map { part in
            (part.start.timeIntervalSince(block.start) / 3600 * hour, phase == .done && part.end >= block.end ? height : min(height, part.end.timeIntervalSince(block.start) / 3600 * hour))
        }
        let gone = real.last?.bottom ?? 0, waiting = headed && !LevelText.fills(head: Self.head, level: gone / scale)
        let (level, lift) = waiting ? (0, [CGFloat](repeating: 0, count: 2 + steps.count)) : settle(phase == .done ? 0 : gone)
        let worked = waiting ? [(top: CGFloat(0), bottom: CGFloat(0))] : painted(real, to: level)
        // Where «Mover» would take it: worked out once for all who draw it.
        let later = phase == .missed ? model.saved.later(block, now: now, model.calendar) : nil, offer = later.flatMap(self.offer)
        let full = worked.count == 1 && worked[0].top <= 0 && worked[0].bottom >= height
        ZStack(alignment: .topLeading) {
            // The outline is the sky with the block's own ground over it: two flat layers. Stroking a gradient keeps a picture of each block, 1 MB.
            let ground = block.isEvent ? Color(hex: 0x141416) : waiting ? Color.hour(from).mix(with: .black, by: 0.8) : live ? Color(hex: 0x161618) : phase == .missed || phase == .done ? .black : Color.hour(from).mix(with: .black, by: 0.87), inner = RoundedRectangle(cornerRadius: corners - 2, style: .continuous)
            // Done keeps it too, unseen: gone, its glow stayed behind at the old height while the block closed.
            if held || live || phase == .done { shape.fill(ground).shadow(color: held ? .hour(from).opacity(0.55) : .hour(now.hour).opacity(phase == .paused ? 0.2 : 0.5), radius: held ? 23 : 20, y: held ? 0 : 10).opacity(held || live ? 1 : 0) }
            if block.isEvent { shape.fill(ground) }
            else if phase == .missed { shape.fill(Color(hex: 0x48484C)); inner.fill(ground).padding(2) }
            // Done keeps the outline without showing it: on «Terminar» what was left closes up to now, instead of another block coming in over this one.
            else { ZStack { LinearGradient.sky(from, to).clipShape(shape); inner.fill(ground).padding(2) }.opacity(phase == .done ? 0 : 1) }
            // A level crossing the block: the same text twice, over it in its ink and below it in light. Otherwise once.
            // What changes from one state to another changes at once: fading, there were frames without a title.
            if worked.isEmpty { words(lift, inside: false, offer: offer).transition(.identity) }
            else {
                // What is behind weighs a little less than what is to come.
                LinearGradient.sky(from, to).mask(alignment: .top) { fills(worked) }.clipShape(shape).opacity(strength).transition(.identity)
                // The countdown moves every second: under masks it would redraw the whole block with it.
                if !full { words(lift, inside: false).mask { ZStack(alignment: .top) { Rectangle(); fills(worked).blendMode(.destinationOut) }.compositingGroup() }.transition(.identity) }
                // Ended before the place of its name was filled, its words are there at once: following the colour, for a moment there were none.
                words(lift, inside: true).mask(alignment: .top) { fills(worked).transaction { if phase == .done { $0.animation = nil } } }.transition(.identity)
                if headed { countdown(34, .leading).frame(height: 38 * scale).padding(.leading, 13).padding(.top, 52 * scale).foregroundStyle(waiting ? Color.ink : .over(from + 0.2, dim: strength)).accessibilityHidden(true).transition(.identity) }
                if small, !under { countdown(22, .trailing).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).padding(.trailing, 100).foregroundStyle(Color.over(from + 0.2, dim: strength)).accessibilityHidden(true).transition(.identity) }
            }
            if hasBreaks {
                LinearGradient.sky(from, to).frame(width: 5).overlay(Color.black.opacity(phase == .done ? 0.7 : 0.5))
                    .mask(alignment: .top) { fills(breaks) }
                    .frame(maxWidth: .infinity, alignment: .leading).clipShape(shape).allowsHitTesting(false)
            }
        }
        .frame(height: height).clipShape(Unclipped())
        .contentShape(Reach(up: min(spare, free.up), down: min(spare, free.down)))
        .onTapGesture { point in
            if let first = measured.first, phase == .done || (point.x < 155 && point.y < 55 * scale) {
                editing = first
            } else if [.planned, .due, .running, .paused, .missed].contains(phase) {
                Haptic.pick(light: true); model.edit(model.saved.block(block.id) ?? block)
            }
        }
        .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if let part = editing {
                StretchEditor(parts: measured, initial: part) { selected, start, end in
                    if let id = owner(selected) { model.correctTime(id, selected, start, end) }
                    editing = nil
                }
            }
        }
        .gesture(hold)
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken).accessibilityAddTraits(.isButton).accessibilityActions { actions(later) }.accessibilityIdentifier("bloque-\(block.id)")
        .overlay(alignment: .topLeading) { controls(lift, offer) }
        .overlay(alignment: .top) {
            if correcting != nil, let wanted {
                Text(wanted.clock).monospacedDigit().padding(6).background(.regularMaterial, in: Capsule()).allowsHitTesting(false)
            }
        }
        .scaleEffect(held ? 1.025 : 1).animation(Move.smooth, value: held).animation(Move.smooth, value: waiting)
    }

    private func fills(_ parts: [(top: CGFloat, bottom: CGFloat)]) -> some View {
        ZStack(alignment: .top) {
            Color.clear
            ForEach(parts.indices, id: \.self) { i in
                Rectangle().frame(height: max(0, parts[i].bottom - parts[i].top)).offset(y: parts[i].top)
            }
        }
    }
    /// Pauses have their own edge marks. The level stays continuous across them.
    private func painted(_ real: [(top: CGFloat, bottom: CGFloat)], to level: CGFloat) -> [(top: CGFloat, bottom: CGFloat)] {
        guard live else {
            guard hasBreaks, let first = real.first, let last = real.last else { return real }
            return [(first.top, last.bottom)]
        }
        if stacked { return real.isEmpty ? [] : [(top: 0, bottom: level)] }
        guard headed else { return [(top: 0, bottom: height)] }
        return [(top: 0, bottom: min(height, max(Self.head * scale, level)))]
    }
    /// The edge moves between checklist rows. Text and tap targets stay together.
    private func settle(_ level: CGFloat) -> (level: CGFloat, lift: [CGFloat]) {
        let still = [CGFloat](repeating: 0, count: 2 + steps.count)
        guard live, headed || stacked else { return (level, still) }
        let row = (level / scale - stepTop) / 34
        if row >= 0, row < CGFloat(steps.count) { return ((stepTop + 34 * row.rounded()) * scale, still) }
        guard stacked else { return (level, still) }
        let title = (tall.title ?? 22 * scale) / scale
        let found = LevelText.settle(level: level / scale, [.init([(11.5, Double(title) - 3), (Double(11 + title), Double((tall.line ?? 18 * scale) / scale) - 2)], room: Double(stepTop))])
        return (min(height, max(0, found.level * scale)), found.offsets[0].map { CGFloat($0) * scale } + Array(still.dropFirst(2)))
    }

    private func words(_ lift: [CGFloat], inside: Bool, offer: Offer? = nil) -> some View {
        let ink: Color = inside ? .over(from + 0.2, dim: strength) : block.isEvent || phase == .missed ? .second : .ink, second = block.isEvent ? Color.quiet : inside ? ink : ink.opacity(0.85)
        let title: Color = inside ? ink : block.isEvent || phase == .missed ? .second : live ? .ink : Color(DayColor.title(hour: from + 0.1))
        // With both buttons on the second line the title keeps to the first.
        let row = offer?.spot == .row, wraps = wraps && !row, extra = offer.map { $0.spot == .beside || row ? $0.width + 8 : 0 } ?? 0
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    let name = Text(block.title).font(.system(size: (room < 26 ? 14 : 16) * scale, weight: .semibold)).foregroundStyle(title)
                    // With no line under it, when it is (or how long is left) goes after the title, never at the other end; and it gives way to it.
                    if tight, !large {
                        ViewThatFits(in: .horizontal) {
                            if let whose, !live { HStack(alignment: .firstTextBaseline, spacing: 8) { name.fixedSize(); Text(when + whose).font(.system(size: 13 * scale).monospacedDigit()).foregroundStyle(second).fixedSize() } }
                            HStack(alignment: .firstTextBaseline, spacing: 8) { name.fixedSize(); inlineClock(live ? Self.clock(block.remaining(at: now)) : when).font(.system(size: 13 * scale).monospacedDigit()).foregroundStyle(second).fixedSize().transaction { $0.animation = nil } }
                            name.lineLimit(1)
                        }.transition(.identity)
                    } else { name.lineLimit(large ? 4 : doubled ? 2 : wraps ? (small ? 2 : 3) : 1).minimumScaleFactor(large ? 0.5 : small ? 0.85 : 1) }
                    Spacer(minLength: 0)
                }.frame(minHeight: large && tight ? nil : 22 * scale, maxHeight: large || wraps ? nil : (doubled ? 40 : 22) * scale).layoutPriority(1).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall.title = $0 }.padding(.trailing, big ? (stacked ? 0 : 118 * scale) : row ? 0 : action != nil && !below ? actionWidth + extra : small ? smallWidth : 0).offset(y: lift[0])
                if stacked { countdown(18).frame(height: 18 * scale).offset(y: lift[1]) }
                else if beside { ViewThatFits(in: .horizontal) { Text(line).fixedSize(); Color.clear.frame(width: 1) }.font(.system(size: 13 * scale).monospacedDigit()).frame(height: 18 * scale, alignment: .leading).padding(.trailing, actionWidth) }
                else if showsLine { ViewThatFits(in: .horizontal) {
                    // Whose it is goes after when it is, whole or not at all.
                    if let whose, phase != .paused { Text(line + whose).fixedSize() }
                    inlineClock(line)
                }.font(.system(size: 13 * scale).monospacedDigit()).lineLimit(wraps ? 2 : 1).minimumScaleFactor(narrow ? 0.85 : 1).frame(minHeight: 18 * scale, maxHeight: wraps ? nil : 18 * scale).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall.line = $0 }.padding(.trailing, headed ? 118 : small ? smallWidth : row ? actionWidth + extra : 0).offset(y: lift[1]) }
            // One line gives way to the next at once: fading, one was read over the other.
            }.contentTransition(.identity).frame(maxHeight: large ? wordsRoom : wraps ? height - (offer?.spot == .bottom ? 40 : 18 + foot) * scale : nil, alignment: large && tight ? .center : .top).padding(.horizontal, 14).padding(.top, tight ? (large ? 2 * scale : max(0, (height - 22 * scale) / 2)) : (beside ? 6 : room < 60 && !large ? max(2, (room - 40) / 2) : 10) * scale)
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                HStack(spacing: 11) {
                    Check(on: step.done, ring: ink, fill: ink).font(.system(size: 19 * scale))
                    Text(step.title).font(.system(size: 15 * scale)).lineLimit(large ? 2 : 1).minimumScaleFactor(large ? 0.6 : 1)
                    if i == steps.count - 1, found.count > steps.count { Text("+\(found.count - steps.count)").font(.system(size: 15 * scale)).fixedSize() }
                }.frame(height: 34 * scale).padding(.leading, 14).padding(.trailing, stacked && (i == steps.count - 1 || room - 59 - 34 * CGFloat(i + 1) < 50) ? 124 : 14).offset(y: (stepTop + 34 * CGFloat(i)) * scale + lift[i + 2]).transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }.foregroundStyle(ink).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).accessibilityHidden(true)
    }
    @ViewBuilder private func inlineClock(_ fallback: String) -> some View {
        if let pause = block.openPause, tight || narrow || under {
            pauseTime(pause.start, label: true)
        } else { Text(fallback) }
    }
    private func pauseTime(_ start: Date, label: Bool) -> some View {
        let since = Place.real(start)
        return TimelineView(.periodic(from: since, by: 1)) { context in
            Text((label ? "En pausa · " : "") + Self.pauseClock(context.date.timeIntervalSince(since)))
                .minimumScaleFactor(0.55)
        }
    }
    private func countdown(_ size: CGFloat, _ side: TextAlignment = .trailing) -> some View {
        Group {
            if let pause = block.openPause { pauseTime(pause.start, label: stacked || headed) }
            else { Text(timerInterval: Place.real(min(now, block.end))...Place.real(block.end), countsDown: true) }
        }.font(.system(size: size * scale, weight: .light).monospacedDigit()).tracking(-0.04 * size * scale).multilineTextAlignment(side).lineLimit(1)
    }
    static func pauseClock(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        return s >= 3600 ? clock(Double(s)) : String(format: "%02d:%02d", s / 60, s % 60)
    }
    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded()), h = s / 3600
        return h > 0 ? String(format: "%d:%02d:%02d", h, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    /// An hour, the usual length: the buttons go beside the text, not under it.
    private var small: Bool { live && !big && room > 40 && !narrow }
    /// With larger text the big countdown left its name no room for a word: how long is left goes under it.
    private var under: Bool { small && scale > 1.1 }
    /// Its buttons, and the time left before them.
    private var smallWidth: CGFloat { under ? 98 : 104 + (block.remaining(at: now) >= 3600 ? 80 : 58) * scale }
    /// One kind of thing in one place: under the title, always when it is. What is done says after it what it took.
    private var line: String {
        if headed, phase == .paused { return when }
        if under { return Self.clock(block.remaining(at: now)) }
        if narrow, phase == .running { return [Self.clock(block.remaining(at: now)), "hasta " + block.end.clock].joined(separator: " · ") }
        return phase == .done ? when + " · " + Spanish.duration(block.workedTime(at: now)) : phase == .paused ? "En pausa" + (small ? "" : " · " + when) : when
    }
    private var whose: String? {
        guard !block.isEvent, !large else { return nil }
        if (phase == .planned || phase == .due), block.tasks.count > 1 { return " · \(block.tasks.count) tareas" }
        if block.tasks.count == 1, steps.isEmpty, let task = found.first, task.title != block.title { return " · " + task.title }
        return block.project.isEmpty || block.project == block.title ? nil : " · " + block.project
    }
    private var when: String { "\(block.start.clock) – \((live ? block.end : end).clock)" }

    // MARK: Buttons

    /// What an unmeasured block offers on the spot.
    private var action: (String, () -> Void)? {
        if let call = block.call(at: now) { return ("Unirse", { open(call) }) }
        return held ? nil : phase == .due || model.next == block.id ? ("Empezar", { model.start(block.id) }) : phase == .missed ? ("Lo hice", { model.didIt(block.id) }) : nil
    }
    /// Half the width: its buttons go to the foot, or the title had room for three letters. The words end above them.
    private var below: Bool { (narrow || large) && action != nil && room >= 52 }
    /// In an hour the button is beside the second line, not under it.
    private var beside: Bool { below && room < 50 + foot }
    private var feet: Bool { narrow && live && room > 120 }
    private var foot: CGFloat { below ? 26 : feet ? 52 : 0 }
    /// Beside the name it does not grow as much: the name needs the room more.
    private var press: CGFloat { below ? scale : min(scale, 1.4) }
    private var actionWidth: CGFloat { (phase == .missed ? 72 : 84) * press }
    /// «Mover a 17:00» on a past block nobody did. Beside «Lo hice» while the whole title fits; else both on the second line of an hour, or it
    /// alone where there is more: under the project, or at the bottom if the title or what is in it take two lines. Where it does not fit, its
    /// sheet and VoiceOver have it.
    private struct Offer { enum Spot { case beside, row, low, bottom }; var to: Date, text: String, width: CGFloat, spot: Spot }
    private func wide(_ text: String, _ size: CGFloat) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size * scale, weight: .semibold)]).width) }
    private func offer(_ to: Date) -> Offer? {
        // Sharing its hours, or with very large text, there is no room for both: its own go to the foot.
        guard !held, !narrow, !large else { return nil }
        let text = Spanish.move(block, to: to, now: now, model.calendar), own = wide(text, 13) + 20, both = own + 8 + actionWidth
        let title = 38 + wide(block.title, 16) + (tight ? wide(when, 13) + 10 : 0), one = title + actionWidth <= width && 28 + wide(line, 13) <= width
        let spot: Offer.Spot? = title + both <= width ? .beside : room >= 80 ? (own + 20 <= width ? one ? .low : .bottom : nil) : room >= 52 && both + 20 <= width ? .row : nil
        return spot.map { Offer(to: to, text: text, width: own, spot: $0) }
    }
    private func mover(_ offer: Offer) -> some View {
        Button { model.moveLater(block.id, to: offer.to) } label: { Text(offer.text).font(.system(size: 13 * scale, weight: .semibold)).lineLimit(1).fixedSize() }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.mini).tint(.gray).contentShape(reach(22 * scale))
            .accessibilityLabel("\(Spanish.move(block, to: offer.to, now: now, model.calendar, whole: true)), \(block.title)").accessibilityIdentifier("mover-\(block.id)")
    }
    @ViewBuilder private func controls(_ lift: [CGFloat], _ offer: Offer?) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            if let action {
                HStack(spacing: 8) {
                if let offer, offer.spot == .beside || offer.spot == .row { mover(offer) }
                Button(action: action.1) { Text(action.0).font(.system(size: 13 * press, weight: .semibold)) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.mini).tint(block.isEvent ? .green : phase == .missed ? .gray : .hour(max(8, min(20, from)))).contentShape(reach(22 * press))
                    .accessibilityLabel("\(action.0), \(block.title)").accessibilityIdentifier("accion-\(block.id)")
                }.frame(maxWidth: .infinity, minHeight: 22 * press, maxHeight: 22 * press, alignment: .trailing)
                    .padding(.trailing, 10).padding(.top, below ? height - 28 * scale : tight ? max(0, (height - 22 * press) / 2) : (offer?.spot == .row ? 31 : 10) * scale)
            }
            if let offer, offer.spot == .low || offer.spot == .bottom {
                mover(offer).frame(maxWidth: .infinity, minHeight: 22 * scale, maxHeight: 22 * scale, alignment: .trailing)
                    .padding(.trailing, 10).padding(.top, offer.spot == .low ? 52 * scale : height - 28 * scale)
            }
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                Button { model.step(step) } label: { Color.clear.frame(maxWidth: .infinity).frame(height: 34 * scale).contentShape(.rect.inset(by: min(0, (34 * scale - 44) / 2))) }
                    .padding(.trailing, stacked ? 124 : 14).offset(y: (stepTop + 34 * CGFloat(i)) * scale + lift[i + 2])
                    .accessibilityLabel((step.done ? "Desmarcar " : "Completar ") + step.title).accessibilityAddTraits(step.done ? .isSelected : []).accessibilityIdentifier("paso-\(step.id)")
            }
            if big || small || feet {
                HStack(spacing: 8) {
                    if phase == .paused {
                        Button("Seguir", systemImage: "play.fill") { model.togglePause() }
                            .buttonStyle(.glassProminent).tint(.white).foregroundStyle(.black).accessibilityIdentifier("pausar")
                    } else {
                        Button("Pausar", systemImage: "pause.fill") { model.togglePause() }.accessibilityIdentifier("pausar")
                    }
                    Button("Terminar", systemImage: "stop.fill") { model.finish() }.accessibilityIdentifier("terminar")
                }.labelStyle(.iconOnly).font(.system(size: 17, weight: .semibold)).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(small ? .small : .large)
                    .padding(.trailing, 10).padding(.vertical, small ? 0 : 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: small ? .trailing : headed ? .topTrailing : .bottomTrailing).transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }.frame(height: height)
    }

    // MARK: Finger

    /// What a low block lacks to be touched well, over and under it.
    private var spare: CGFloat { max(0, (44 - height) / 2) }
    /// A button of it, in one of a single line: it reaches no other block either.
    private func reach(_ tall: CGFloat) -> Reach {
        let inside = tight ? max(0, (height - tall) / 2) : 11
        return Reach(up: min(11, inside + free.up), down: min(11, inside + free.down), side: 11)
    }
    private var hold: HoldAndDrag {
        HoldAndDrag(scroll: scroll, enabled: !block.isEvent && (phase != .done || !measured.isEmpty)) { point in
            correcting = nil
            let bottom = point.y >= height - min(22, height * 0.5)
            if let first = measured.first, let last = measured.last,
               phase == .done || point.y < min(22, height * 0.5) || (bottom && last.end != nil) {
                stretching = bottom && last.end != nil
                correcting = stretching ? last : first
                wanted = nil; Haptic.pick(); return
            }
            stretching = live || point.y > height - min(22, height * 0.4); wanted = nil
            model.hold(block.id)
        } moved: { distance in
            if let part = correcting {
                let base = stretching ? part.end ?? part.start : part.start
                wanted = abs(distance) < 4 ? nil : Date(timeIntervalSince1970: ((base.timeIntervalSince1970 + distance * 3600 / hour) / 60).rounded() * 60)
                return
            }
            guard let base = model.saved.block(block.id), model.held == block.id, abs(distance) >= 4 || wanted != nil else { return }
            let quarters = (distance / hour * 4).rounded() * 900
            if stretching {
                wanted = base.projectedEnd(at: now).addingTimeInterval(quarters); model.drag(block.id, end: wanted)
            } else {
                let day = Day(base.start, model.calendar)
                wanted = max(day.start(model.calendar), base.start.addingTimeInterval(quarters)); model.drag(block.id, start: wanted)
            }
        } ended: { cancelled in
            if let part = correcting {
                defer { correcting = nil; wanted = nil }
                guard !cancelled, let wanted, let id = owner(part) else { return }
                model.correctTime(id, part, stretching ? part.start : wanted, stretching ? wanted : part.end)
                return
            }
            if cancelled { model.cancelHold(); return }
            let fits = model.draft?.block(block.id)
            // The last place that fitted, not where the finger ended.
            if stretching { model.drop(block.id, end: wanted == nil ? nil : fits?.end) } else { model.drop(block.id, start: wanted == nil ? nil : fits?.start) }
        }
    }

    // MARK: VoiceOver

    private var spoken: String {
        let hours = "de \(block.start.clock) a \(end.clock)"
        let state = switch phase {
        case .event: "cita"
        case .planned: "previsto"
        case .due: "es su hora, sin empezar"
        case .running: "en marcha, quedan \(Spanish.spokenDuration(block.remaining(at: now)))"
        case .paused: "en pausa desde hace \(Spanish.spokenDuration(max(0, now.timeIntervalSince(block.openPause?.start ?? now))))"
        case .done: "hecho, \(Spanish.spokenDuration(block.workedTime(at: now)))"
        case .missed: "sin medir"
        }
        let project = block.project == block.title ? "" : block.project
        let contents = found.count == 1 ? found.first?.title ?? "" : found.isEmpty ? "" : "\(found.count) tareas"
        return [block.title, project, hours, state, contents == block.title ? "" : contents].filter { !$0.isEmpty }.joined(separator: ", ")
    }
    @ViewBuilder private func actions(_ later: Date?) -> some View {
        if let later { Button(Spanish.move(block, to: later, now: now, model.calendar, whole: true)) { model.moveLater(block.id, to: later) } }
        if [.planned, .due, .missed].contains(phase) {
            Button("Empezar ahora") { model.start(block.id) }
            Button("Mover 15 minutos más tarde") { model.move(block.id, start: block.start.addingTimeInterval(900)) }
            Button("Mover 15 minutos antes") { model.move(block.id, start: block.start.addingTimeInterval(-900)) }
            Button("Mover una hora más tarde") { model.move(block.id, start: block.start.addingTimeInterval(3600)) }
            Button("Mover una hora antes") { model.move(block.id, start: block.start.addingTimeInterval(-3600)) }
            if let next = model.saved.tomorrow(block, now: now, model.calendar) { Button(Spanish.tomorrow(next, model.calendar)) { model.move(block.id, start: next.same) } }
            Button("Alargar 15 minutos") { model.extend(block) }
            Button("Acortar 15 minutos") { model.move(block.id, end: block.end.addingTimeInterval(-900)) }
            Button("Devolver a la lista") { model.toList(block) }
        }
        if live {
            Button("Alargar 15 minutos") { model.extend(block) }
            Button(phase == .paused ? "Seguir" : "Pausar") { model.togglePause() }
            Button("Terminar") { model.finish() }
        }
    }
}
/// Lets the glow out while keeping one place to clip.
private struct Unclipped: Shape { func path(in r: CGRect) -> Path { Path(r.insetBy(dx: -80, dy: -80)) } }

/// The box, and so much more over it, under it and at its sides.
private struct Reach: Shape {
    var up: CGFloat, down: CGFloat, side: CGFloat = 0
    func path(in rect: CGRect) -> Path { Path(CGRect(x: rect.minX - side, y: rect.minY - up, width: rect.width + 2 * side, height: rect.height + up + down)) }
}

private struct StretchEditor: View {
    @Environment(\.dismiss) private var dismiss
    var parts: [WorkStretch]
    @State var initial: WorkStretch
    var save: (WorkStretch, Date, Date?) -> Void
    @State private var start: Date?
    @State private var end: Date?
    var body: some View {
        NavigationStack {
            Form {
                if parts.count > 1 {
                    Picker("Tramo", selection: $initial) {
                        ForEach(parts, id: \.self) { part in Text(part.start.clock).tag(part) }
                    }.onChange(of: initial) { start = nil; end = nil }
                }
                DatePicker("Inicio", selection: Binding(get: { start ?? initial.start }, set: { start = $0 }), displayedComponents: .hourAndMinute)
                if let stop = initial.end {
                    DatePicker("Fin", selection: Binding(get: { end ?? stop }, set: { end = $0 }), displayedComponents: .hourAndMinute)
                }
            }
            .navigationTitle("Ajustar trabajo").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar") { save(initial, start ?? initial.start, end ?? initial.end) } }
            }
        }.presentationDetents([.medium])
    }
}

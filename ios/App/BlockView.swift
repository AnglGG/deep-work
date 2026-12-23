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
    var scroll: ScrollHandle
    /// What the finger is doing: moving, or stretching the lower edge.
    @State private var stretching = false
    @State private var wanted: Date?

    private var now: Date { model.now }
    private var phase: Phase { block.phase(at: now) }
    private var live: Bool { phase == .running || phase == .paused }
    private var held: Bool { model.held == block.id }
    private var from: Double { block.start.hour }
    private var end: Date { block.projectedEnd(at: now) }
    private var to: Double { from + end.timeIntervalSince(block.start) / 3600 }
    /// Height in the prototype's points: what fits does not depend on the text size.
    private var room: CGFloat { height / scale }
    private var tight: Bool { room < 34 }
    private var big: Bool { live && room > 96 && !narrow }
    /// With height to spare, a long title is read whole. Not while it runs the whole width: its lines step aside for the level.
    private var wraps: Bool { (!live || narrow) && steps.isEmpty && room > 76 + foot }
    /// With very large text the countdown goes under the title instead of beside it.
    private var stacked: Bool { big && large }
    /// Very large text: a name is never cut. It takes the lines there is room for, before anything else, and only then it gets smaller.
    private var large: Bool { scale > 1.4 }
    private var wordsRoom: CGFloat { max(18 * scale, height - (tight ? 4 : beside ? 10 : 14) * scale - (big ? max(0, room - 58) : beside ? 0 : below ? 26 : feet ? foot : 0) * scale) }
    private var showsLine: Bool { !line.isEmpty && !beside && !stacked && room >= (large && !live ? 84 + foot : 48) }
    private var steps: [TaskEntry] {
        guard live || phase == .done, room > 150, block.tasks.count > 1 else { return [] }
        return Array(block.tasks.compactMap { model.agenda.task($0) }.prefix(Int((room - 59 - 8 - (feet ? foot : 0)) / 34)))
    }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: tight ? 10 : 16, style: .continuous) }

    var body: some View {
        let worked: [(top: CGFloat, bottom: CGFloat)] = block.worked(at: now).map { part in
            (part.start.timeIntervalSince(block.start) / 3600 * hour, phase == .done && part.end >= block.end ? height : min(height, part.end.timeIntervalSince(block.start) / 3600 * hour))
        }
        let level = phase == .done ? 0 : worked.last?.bottom ?? 0
        // Where «Mover» would take it: worked out once for all who draw it.
        let later = phase == .missed ? model.saved.later(block, now: now, model.calendar) : nil, offer = later.flatMap(self.offer)
        let lift = offsets(level), full = worked.count == 1 && worked[0].top <= 0 && worked[0].bottom >= height
        ZStack(alignment: .topLeading) {
            // The outline is the sky with the block's own ground over it: two flat layers. Stroking a gradient keeps a picture of each block, 1 MB.
            let ground = block.isEvent ? Color.surface : live ? Color(hex: 0x161618) : .black, inner = RoundedRectangle(cornerRadius: (tight ? 10 : 16) - 2, style: .continuous)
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
                LinearGradient.sky(from, to).mask(alignment: .top) { fills(worked) }.clipShape(shape).transition(.identity)
                // The countdown moves every second: under masks it would redraw the whole block with it.
                if !full { words(lift, inside: false, clock: crossing(level)).mask { ZStack(alignment: .top) { Rectangle(); fills(worked).blendMode(.destinationOut) }.compositingGroup() }.transition(.identity) }
                words(lift, inside: true, clock: crossing(level)).mask(alignment: .top) { fills(worked) }.transition(.identity)
                if big && !stacked && !crossing(level) { corner.foregroundStyle(level > 28 * scale ? .over(from + 0.2) : Color.ink).accessibilityHidden(true).transition(.identity) }
            }
        }
        .frame(height: height).clipShape(Unclipped())
        .contentShape(.rect.inset(by: height < 44 ? (height - 44) / 2 : 0))
        .onTapGesture { if [.planned, .due, .running, .paused, .missed].contains(phase) { Haptic.pick(light: true); model.edit(block) } }
        .gesture(hold)
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken).accessibilityAddTraits(.isButton).accessibilityActions { actions(later) }.accessibilityIdentifier("bloque-\(block.id)")
        .overlay(alignment: .topLeading) { controls(lift, offer) }
        .scaleEffect(held ? 1.025 : 1).animation(Move.smooth, value: held)
    }

    private func fills(_ parts: [(top: CGFloat, bottom: CGFloat)]) -> some View {
        ZStack(alignment: .top) {
            Color.clear
            ForEach(parts.indices, id: \.self) { i in
                // A pause is a clean cut, always visible.
                Rectangle().frame(height: max(0, parts[i].bottom - parts[i].top - (i > 0 ? 2 : 0))).offset(y: parts[i].top + (i > 0 ? 2 : 0))
            }
        }
    }
    /// Title, project and steps step aside so the level never cuts them.
    private func offsets(_ level: CGFloat) -> [CGFloat] {
        let lines = [(top: 10.0, height: 22.0), (32, 18)] + steps.indices.map { (59 + 34 * Double($0) + 5, 24) }
        // An hour has no room to step aside: they went out of the block or over each other. In both inks they are read through the level.
        guard live, !tight, big else { return lines.map { _ in 0 } }
        return LevelText.offsets(level: level / scale, lines: lines, spare: min(14, room - 58 - 34 * CGFloat(steps.count))).map { $0 * scale }
    }

    /// The level is going through the countdown: only then both inks are needed.
    private func crossing(_ level: CGFloat) -> Bool { level > 12 * scale && level < 46 * scale }
    private var corner: some View { countdown(34).frame(height: 40 * scale).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 14).padding(.top, 8 * scale) }
    private func words(_ lift: [CGFloat], inside: Bool, clock: Bool = true, offer: Offer? = nil) -> some View {
        let ink: Color = inside ? .over(from + 0.2) : block.isEvent || phase == .missed ? .second : .ink
        let title: Color = inside ? ink : block.isEvent || phase == .missed ? .second : live ? .ink : Color(DayColor.title(hour: from + 0.1))
        // With both buttons on the second line the title keeps to the first.
        let row = offer?.spot == .row, wraps = wraps && !row, extra = offer.map { $0.spot == .beside || row ? $0.width + 8 : 0 } ?? 0
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(block.title).font(.system(size: 16 * scale, weight: .semibold)).foregroundStyle(title).lineLimit(large ? 4 : wraps ? 3 : 1).minimumScaleFactor(large ? 0.5 : 1)
                    Spacer(minLength: 0)
                    if !big, !under, !detail.isEmpty { Text(detail).font(.system(size: 13 * scale).monospacedDigit()).fixedSize().transaction { $0.animation = nil }.transition(.identity) }
                }.frame(minHeight: large && tight ? nil : 22 * scale, maxHeight: large || wraps ? nil : 22 * scale).layoutPriority(1).padding(.trailing, big ? (stacked ? 0 : 118 * scale) : row ? 0 : action != nil && !below ? actionWidth + extra : small ? 98 : 0).offset(y: lift[0])
                if stacked { countdown(18).frame(height: 18 * scale).offset(y: lift[1]) }
                else if beside { ViewThatFits(in: .horizontal) { Text(line).fixedSize(); Color.clear.frame(width: 1) }.font(.system(size: 13 * scale).monospacedDigit()).frame(height: 18 * scale, alignment: .leading).padding(.trailing, actionWidth) }
                else if showsLine { Text(line).font(.system(size: 13 * scale).monospacedDigit()).lineLimit(wraps ? 2 : 1).minimumScaleFactor(narrow ? 0.85 : 1).frame(minHeight: 18 * scale, maxHeight: wraps ? nil : 18 * scale).padding(.trailing, small ? 98 : row ? actionWidth + extra : 0).offset(y: lift[1]) }
            // One line gives way to the next at once: fading, one was read over the other.
            }.contentTransition(.identity).frame(maxHeight: large ? wordsRoom : wraps ? height - (offer?.spot == .bottom ? 40 : 18 + foot) * scale : nil, alignment: large && tight ? .center : .top).padding(.horizontal, 14).padding(.top, tight ? (large ? 2 * scale : max(0, (height - 22 * scale) / 2)) : (beside ? 6 : 10) * scale)
            if big && !stacked && clock { corner }
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                HStack(spacing: 11) {
                    Check(on: step.done, ring: ink, fill: ink).font(.system(size: 19 * scale))
                    Text(step.title).font(.system(size: 15 * scale)).lineLimit(large ? 2 : 1).minimumScaleFactor(large ? 0.6 : 1)
                }.frame(height: 34 * scale).padding(.leading, 14).padding(.trailing, !narrow && (i == steps.count - 1 || room - 59 - 34 * CGFloat(i + 1) < 50) ? 124 : 14).offset(y: (59 + 34 * CGFloat(i)) * scale + lift[i + 2]).transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }.foregroundStyle(ink).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).accessibilityHidden(true)
    }
    private func countdown(_ size: CGFloat) -> some View {
        Group {
            if phase == .paused { Text(Self.clock(block.remaining(at: now))) }
            else { Text(timerInterval: Place.real(min(now, block.end))...Place.real(block.end), countsDown: true) }
        }.font(.system(size: size * scale, weight: .light).monospacedDigit()).tracking(-0.04 * size * scale).multilineTextAlignment(.trailing).lineLimit(1)
    }
    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded()), h = s / 3600
        return h > 0 ? String(format: "%d:%02d:%02d", h, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    /// An hour, the usual length: the buttons go beside the text, not under it.
    private var small: Bool { live && !big && room > 40 && !narrow }
    /// Beside those buttons the title has little room: the time left goes under it, or the title was cut.
    private var under: Bool { (small || narrow) && room >= 48 }
    /// Beside a button at the foot only the hour fits.
    private var line: String { [under ? detail : "", beside ? "" : about].filter { !$0.isEmpty }.joined(separator: " · ") }
    /// While it runs, until when; else its project, or what is in it.
    private var about: String {
        let own = model.agenda.subtitle(of: block)
        switch phase {
        case .running:
            let several = block.tasks.count > 1 && steps.isEmpty
            // With the time left before it there is no room for the project too, and until when was cut.
            return [several ? own : under ? "" : block.project, (narrow ? "hasta " : "hasta las ") + block.end.clock].filter { !$0.isEmpty }.joined(separator: " · ")
        case .paused: return "En pausa"
        default: return steps.isEmpty ? own : block.project
        }
    }
    /// Planned on the hour or the half, the column of hours beside it already says when. It says it itself at 10:10, or while now hides that hour.
    private var detail: String {
        if held { return "\(block.start.clock) – \(block.end.clock)" }
        if live { return Self.clock(block.remaining(at: now)) }
        if phase == .done { return Spanish.duration(block.workedTime(at: now)) }
        return model.calendar.component(.minute, from: block.start) % 30 == 0 && !model.nowCovers(block.start) ? "" : block.start.clock
    }

    // MARK: Buttons

    /// What an unmeasured block offers on the spot.
    private var action: (String, () -> Void)? {
        if let call = block.call(at: now) { return ("Unirse", { open(call) }) }
        return held ? nil : phase == .due || model.next == block.id ? ("Empezar", { model.start(block.id) }) : phase == .missed ? ("Lo hice", { model.didIt(block.id) }) : nil
    }
    /// Half the width: its buttons go to the foot, or the title had room for three letters. The words end above them.
    private var below: Bool { (narrow || large) && action != nil && room >= 56 }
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
    private func offer(_ to: Date) -> Offer? {
        // Sharing its hours, or with very large text, there is no room for both: its own go to the foot.
        guard !held, !narrow, !large else { return nil }
        func wide(_ text: String, _ size: CGFloat) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size * scale, weight: .semibold)]).width) }
        let text = Spanish.move(block, to: to, now: now, model.calendar), own = wide(text, 13) + 20, both = own + 8 + actionWidth
        let title = 38 + wide(block.title, 16) + (detail.isEmpty ? 0 : wide(detail, 13) + 10), one = title + actionWidth <= width && 28 + wide(about, 13) <= width
        let spot: Offer.Spot? = title + both <= width ? .beside : room >= 80 ? (own + 20 <= width ? one ? .low : .bottom : nil) : room >= 56 && both + 20 <= width ? .row : nil
        return spot.map { Offer(to: to, text: text, width: own, spot: $0) }
    }
    private func mover(_ offer: Offer) -> some View {
        Button { model.moveLater(block.id, to: offer.to) } label: { Text(offer.text).font(.system(size: 13 * scale, weight: .semibold)).lineLimit(1).fixedSize() }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.mini).tint(.gray).contentShape(.rect.inset(by: -11))
            .accessibilityLabel("\(Spanish.move(block, to: offer.to, now: now, model.calendar, whole: true)), \(block.title)").accessibilityIdentifier("mover-\(block.id)")
    }
    @ViewBuilder private func controls(_ lift: [CGFloat], _ offer: Offer?) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            if let action {
                HStack(spacing: 8) {
                if let offer, offer.spot == .beside || offer.spot == .row { mover(offer) }
                Button(action: action.1) { Text(action.0).font(.system(size: 13 * press, weight: .semibold)) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.mini).tint(block.isEvent ? .green : phase == .missed ? .gray : .hour(max(8, min(20, from)))).contentShape(.rect.inset(by: -11))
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
                    .padding(.trailing, 124).offset(y: (59 + 34 * CGFloat(i)) * scale + lift[i + 2])
                    .accessibilityLabel((step.done ? "Desmarcar " : "Completar ") + step.title).accessibilityAddTraits(step.done ? .isSelected : []).accessibilityIdentifier("paso-\(step.id)")
            }
            if big || small || feet {
                HStack(spacing: 8) {
                    Button(phase == .paused ? "Seguir" : "Pausar", systemImage: phase == .paused ? "play.fill" : "pause.fill") { model.togglePause() }.contentTransition(.symbolEffect(.replace)).accessibilityIdentifier("pausar")
                    Button("Terminar", systemImage: "stop.fill") { model.finish() }.accessibilityIdentifier("terminar")
                }.labelStyle(.iconOnly).font(.system(size: 17, weight: .semibold)).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(small ? .small : .large)
                    .padding(.trailing, 10).padding(.bottom, small ? 0 : 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: small ? .trailing : .bottomTrailing).transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }.frame(height: height)
    }

    // MARK: Finger

    private var hold: HoldAndDrag {
        HoldAndDrag(scroll: scroll, enabled: !block.isEvent && phase != .done) { point in
            stretching = live || point.y > height - min(22, height * 0.4); wanted = nil
            model.hold(block.id)
        } moved: { distance in
            guard let base = model.saved.block(block.id), model.held == block.id, abs(distance) >= 4 || wanted != nil else { return }
            let quarters = (distance / hour * 4).rounded() * 900
            if stretching {
                wanted = base.projectedEnd(at: now).addingTimeInterval(quarters); model.drag(block.id, end: wanted)
            } else {
                let day = Day(base.start, model.calendar)
                wanted = max(day.start(model.calendar), base.start.addingTimeInterval(quarters)); model.drag(block.id, start: wanted)
            }
        } ended: { cancelled in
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
        case .paused: "en pausa, quedan \(Spanish.spokenDuration(block.remaining(at: now)))"
        case .done: "hecho, \(Spanish.spokenDuration(block.workedTime(at: now)))"
        case .missed: "sin medir"
        }
        return [block.title, block.project, hours, state].filter { !$0.isEmpty }.joined(separator: ", ")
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

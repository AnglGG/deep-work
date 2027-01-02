import DayDomain
import PhoneCore
import SwiftUI

/// Writing down without deciding anything. One line at a time, under the controls; finished, it appears below in the shape of where it will live: a
/// block of its hour's colour, or a line with its circle. Kept from the first letter: pulled down, locked or left for another app, it is all in its place.
struct JotView: View {
    let agenda: Agenda, now: Date
    @Binding var session: CaptureSession
    /// What was written a moment ago, to look at it or to change it.
    var recent: [CaptureSession.Made] = []
    /// `finished`: the line is over. `done`: everything is.
    var typed: (_ finished: Bool) -> Void, done: () -> Void, takeBack: (CaptureSession.Made) -> Void
    /// `leave`: closes without the line being written. `undo`: takes back a finished one, and who made room for it returns.
    var leave: () -> Void, undo: (CaptureSession.Made) -> Void
    /// The microphone: nil where there is none. `asSaid`: what was read whole goes back to his words.
    var speak: (() -> Void)?, hearing = false, levels: [Double] = [], asSaid: (CaptureSession.Made) -> Void = { _ in }
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 33
    /// Of the sign before where it will be, and before who makes room.
    @ScaledMetric(relativeTo: .body) private var wide: CGFloat = 22
    @Environment(\.dynamicTypeSize) private var type
    /// The last one finished here: it is born full of its colour.
    @State private var born: String?

    /// A long one, said in one breath, is seen whole.
    private var big: CGFloat { min(size, 54) * (session.current.count > 70 ? 0.78 : 1) }

    var body: some View {
        let lines = session.preview(over: agenda, with: Capturing.reader, now: now, Place.calendar), one = lines.count == 1 ? lines.first : nil
        let tone = CaptureLines.whole(session.current) ? .amber : one.map { Color.tone($0.jotted) } ?? (lines.isEmpty ? .clear : .quiet)
        let parts = one == nil ? [] : Capturing.reader.whole(session.current, now: now, calendar: Place.calendar, projects: agenda.projects).parts
        VStack(alignment: .leading, spacing: 0) {
            ways
            CaptureField(text: Binding { session.current } set: { session.current = $0; typed($0.contains(where: \.isNewline)) }, parts: parts, color: UIColor(tone), size: big, many: true, back: { session.reopen(); typed(false) }) { enter() }
                .overlay(alignment: .topLeading) {
                    if session.current.isEmpty { Text(session.text.isEmpty ? "Apunta lo que sea" : "Otra cosa").font(.system(size: big, weight: .bold)).tracking(-0.022 * big).foregroundStyle(Color(hex: 0xB2B2B8)).lineLimit(1).minimumScaleFactor(0.6).allowsHitTesting(false).accessibilityHidden(true).transition(.asymmetric(insertion: .opacity, removal: .identity)) }
                }
                .padding(.horizontal, 22).padding(.top, 26)
            place(lines, one, tone).padding(.horizontal, 22)
            history.padding(.horizontal, 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) { if let speak { Microphone(on: hearing, levels: levels, press: speak) } }
        .background {
            // The light follows the day until the text gives us a time of its own.
            let light = Color.hour(one?.jotted.hour ?? now.hour)
            ZStack {
                LinearGradient(colors: [Color(hex: 0x141418), .black], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [light.opacity(one?.jotted.hour == nil ? 0.16 : 0.26), .clear],
                               center: .init(x: 0.92, y: 0.04), startRadius: 0, endRadius: 370)
            }
            .animation(Move.smooth, value: one?.jotted.hour)
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
        }
        .presentationDetents([.large]).presentationDragIndicator(.visible).presentationBackground(.black)
        .accessibilityAction(.escape) { done() }
    }
    /// The ways out, always in sight and never two that say the same: the tick writes down what there is, like pulling the sheet down; the X, only
    /// while there is a line to leave out or nothing at all.
    private var ways: some View {
        let writing = !session.current.allSatisfy(\.isWhitespace)
        return HStack {
            if writing || session.isEmpty { Button("Cerrar", systemImage: "xmark", action: leave).buttonStyle(.glass).tint(.ink).accessibilityLabel(writing ? "Cerrar sin apuntarlo" : "Cerrar").accessibilityIdentifier("cerrar").transition(.opacity) }
            Spacer()
            if !session.isEmpty { Button("Apuntar y cerrar", systemImage: "checkmark", action: done).buttonStyle(.glassProminent).tint(.ink).foregroundStyle(.black).accessibilityIdentifier("apuntar-cerrar").transition(.opacity) }
        }
        .font(.body.weight(.semibold)).labelStyle(.iconOnly).buttonBorderShape(.circle).controlSize(.large).dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16).padding(.top, 20).animation(Move.smooth, value: writing).animation(Move.smooth, value: session.isEmpty)
    }
    private func remove(_ one: CaptureSession.Made) { withAnimation(Move.quick) { session.remove(one); undo(one) } }
    private func enter() {
        guard session.finishLine() else { return done() }
        born = nil; withAnimation(Move.quick) { typed(true); born = session.finished.last?.id }
        if let last = session.finished.last, let said = agenda.jotted(last.id, now: now, Place.calendar)?.said { AccessibilityNotification.Announcement("\(last.title). \(said)").post() }
    }

    /// The last one, the nearest.
    private var history: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !recent.isEmpty { ForEach(recent) { row($0, old: true) }.opacity(0.62).accessibilityElement(children: .contain).accessibilityLabel("Recién apuntado") }
                ForEach(session.finished) { row($0, old: false) }
                // Beside what it takes back, not beside the ways out.
                if let last = session.finished.last {
                    Button("Deshacer") { if last.parts != nil { asSaid(last) } else { remove(last) }; AccessibilityNotification.Announcement("Quitado: \(last.title)").post() }
                        .font(.subheadline.weight(.medium)).buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.ink).accessibilityHint("Quita «\(last.title)»").accessibilityIdentifier("deshacer-apuntado")
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 4).transition(.opacity)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20).padding(.bottom, 14)
        }
        .defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment).scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden).scrollClipDisabled()
        .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16); Color.black }.padding(.horizontal, -22) }
    }
    @ViewBuilder private func row(_ one: CaptureSession.Made, old: Bool) -> some View {
        if let parts = one.parts { whole(one, parts, old: old) }
        else if let jotted = agenda.jotted(one.id, now: now, Place.calendar) {
            Menu {
                Button("Cambiar", systemImage: "pencil") { withAnimation(Move.quick) { session.reopen(one) }; typed(false) }
                Button("Quitar", systemImage: "trash", role: .destructive) { if old { withAnimation(Move.quick) { takeBack(one) } } else { remove(one) } }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    JottedRow(jotted: jotted, fresh: born == one.id)
                    if one.waits == true { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Poniendo cada cosa en su sitio") }.font(.subheadline).foregroundStyle(Color.second).padding(.leading, 39).accessibilityIdentifier("entendiendo") }
                }
            }
                .buttonStyle(.plain).accessibilityLabel([jotted.title, jotted.said, jotted.project].filter { !$0.isEmpty }.joined(separator: ", ")).accessibilityHint("Para cambiarlo o quitarlo").accessibilityIdentifier("apuntado-\(jotted.title)")
                // What leaves goes at once, or its words were read twice.
                .transition(.asymmetric(insertion: .opacity, removal: .identity))
        }
    }
    /// A sentence that was several things: what it is for, and under it each one as it will be seen.
    private func whole(_ one: CaptureSession.Made, _ parts: [String], old: Bool) -> some View {
        let plan = one.plan.flatMap { id in agenda.plan(id) }, rest = parts.filter { $0 != one.plan }.compactMap { agenda.jotted($0, now: now, Place.calendar) }
        return VStack(alignment: .leading, spacing: 0) {
            if let plan {
                HStack(alignment: .firstTextBaseline) {
                    Text(plan.title).font(.title3.weight(.bold)); Spacer(minLength: 8)
                    Text(Spanish.when(plan.day, today: Day(now, Place.calendar), Place.calendar) + (plan.until.map { " al " + Spanish.title($0, Place.calendar).lowercased() } ?? "")).font(.callout.weight(.semibold))
                }.foregroundStyle(Color.amber).padding(.horizontal, 4).padding(.top, 6).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader).accessibilityIdentifier("entendido-plan")
            }
            ForEach(rest) { JottedRow(jotted: $0, fresh: !old).accessibilityElement(children: .combine).accessibilityIdentifier("entendido-\($0.title)") }
        }.transition(.opacity)
    }
    /// One line says where it will be.
    private func place(_ lines: [(jotted: Jotted, card: CapturePreview)], _ one: (jotted: Jotted, card: CapturePreview)?, _ tone: Color) -> some View {
        let already = one.map { one in agenda.similar(to: one.jotted.title, now: now).filter { title in !session.made.contains { $0.title == title } } } ?? []
        // Who has to make room is said before, not after, and in its own line: it is a change he has not asked for.
        let moves = one.flatMap { $0.card.moves }, words = CaptureLines.whole(session.current) ? "Cada cosa a su sitio" : one.map { [$0.jotted.said, already.isEmpty ? nil : "ya lo tenías"].compactMap { $0 }.joined(separator: " · ") } ?? (lines.isEmpty ? "" : "\(lines.count) cosas")
        return VStack(alignment: .leading, spacing: 5) {
            // One under the other, their words begin at the same place.
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let one { Group { if one.jotted.hour == nil { Mark(hour: nil, color: tone, size: 17) } else { Image(systemName: "clock").accessibilityHidden(true) } }.frame(width: wide) }
                Text(words).lineLimit(type.isAccessibilitySize ? 3 : 2)
            }.foregroundStyle(tone == .clear ? .quiet : tone)
            if let moves {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "arrow.turn.right.down").accessibilityHidden(true).frame(width: wide)
                    Text(moves).lineLimit(type.isAccessibilitySize ? 3 : 2)
                }.foregroundStyle(Color.ink)
            }
        }
        .font(.body.weight(.medium)).frame(minHeight: 26, alignment: .leading).padding(.top, 9).contentTransition(.opacity)
        .opacity(words.isEmpty ? 0 : 1).accessibilityElement(children: .combine).accessibilityHidden(words.isEmpty).accessibilityAddTraits(.updatesFrequently).accessibilityIdentifier("destino")
    }
}

/// Something written down, as it will be seen in the day or in the list.
struct JottedRow: View {
    var jotted: Jotted, fresh = false
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var type
    /// How much of its colour is left. Full from its first frame, or it was an outline for one.
    @State private var level: CGFloat

    init(jotted: Jotted, fresh: Bool = false) { self.jotted = jotted; self.fresh = fresh; _level = State(initialValue: fresh && Move.smooth != nil ? 1 : 0) }

    var body: some View {
        if let hour = jotted.hour { block(hour) } else { task }
    }
    private func block(_ hour: Double) -> some View {
        let color = Color.hour(hour), shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return words(title: Color(DayColor.title(hour: hour)), place: .ink)
            .overlay { shape.strokeBorder(color, lineWidth: 2) }
            // Its colour runs out like a level, and each word is always in the ink of what is under it: fading both at once, for a moment
            // the title was the colour of its ground.
            .overlay {
                if level > 0 { words(title: .over(hour), place: .over(hour)).background { shape.fill(color) }.mask { Rectangle().scaleEffect(y: level, anchor: .bottom) }.accessibilityHidden(true) }
            }
            .background { shape.fill(.black).shadow(color: color.opacity(0.42 + 0.33 * level), radius: 11 + 11 * level, y: 5 + 3 * level) }
            .padding(.vertical, 7).contentShape(.rect)
            .onAppear { pour() }.onChange(of: fresh) { pour() }
    }
    private func words(title: Color, place: Color) -> some View {
        let line = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return line {
            Text(jotted.title).font(.system(size: 18 * scale, weight: .semibold)).foregroundStyle(title).multilineTextAlignment(.leading)
            if !type.isAccessibilitySize { Spacer(minLength: 0) }
            Text(jotted.place).font(.system(size: 15 * scale, weight: .medium).monospacedDigit()).foregroundStyle(place).fixedSize()
        }
        .padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
    }
    /// Born full of its colour, in less than a second it is an outline. With «Reducir movimiento», only the outline.
    private func pour() {
        guard fresh, let fall = Move.smooth else { return level = 0 }
        level = 1; withAnimation(fall.delay(0.25)) { level = 0 }
    }
    private var task: some View {
        HStack(alignment: .firstTextBaseline, spacing: 13) {
            Check(on: false, ring: .quiet).font(.system(size: 22 * scale))
            VStack(alignment: .leading, spacing: 1) {
                Text(jotted.title).font(.system(size: 18 * scale)).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                let day = Text(jotted.place).foregroundStyle(Color.amber), project = Text(jotted.project)
                Group { if !jotted.place.isEmpty { if jotted.project.isEmpty { day } else { Text("\(day) · \(project)") } } else if !jotted.project.isEmpty { project } }.font(.system(size: 14 * scale)).foregroundStyle(Color.second)
            }
        }.padding(.vertical, 9).padding(.leading, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
    }
}

/// His microphone: over the keyboard, at hand; while it listens, big and with the voice drawn, to be seen that it does.
private struct Microphone: View {
    var on: Bool, levels: [Double], press: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        VStack(spacing: 24) {
            if on {
                HStack(spacing: 5) {
                    ForEach(0..<11) { i in
                        let level = levels.count > 21 ? levels[i * 2] : 0
                        Capsule().frame(width: 5, height: 8 + 36 * min(1, level * 1.6))
                    }
                }.frame(height: 44).foregroundStyle(Color.amber).animation(still ? nil : .easeOut(duration: 0.12), value: levels).accessibilityHidden(true)
            }
            Button(action: press) {
                Image(systemName: on ? "stop.fill" : "mic.fill").font(.system(size: on ? 30 : 24, weight: .semibold)).foregroundStyle(.black).contentTransition(.symbolEffect(.replace))
                    .frame(width: on ? 86 : 60, height: on ? 86 : 60).background(Color.amber, in: .circle)
            }.buttonStyle(.plain).accessibilityLabel(on ? "Terminar" : "Hablar").accessibilityIdentifier("hablar")
        }
        .frame(maxWidth: .infinity, alignment: on ? .center : .trailing).padding(.trailing, on ? 0 : 16).padding(.bottom, on ? 40 : 14)
        .background(alignment: .bottom) {
            if on { RadialGradient(colors: [Color(hex: 0xFF8A4C).opacity(0.55), .clear], center: .init(x: 0.5, y: 0.8), startRadius: 0, endRadius: 270).frame(height: 480).offset(y: 60).allowsHitTesting(false).transition(.opacity) }
        }
        .animation(Move.smooth, value: on)
    }
}

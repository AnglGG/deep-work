import DayDomain
import PhoneCore
import SwiftUI

/// The day by hours. Its scroll stays the system's: a block is only picked up after holding it.
struct HoursView: View {
    @Environment(DayModel.self) private var model
    @Environment(\.openURL) private var open
    @ScaledMetric(relativeTo: .body) private var type: CGFloat = 1
    @State private var editingPause: BreakSelection?
    @State private var pauseTitle = ""
    private struct BreakSelection {
        let owner: String, pause: Pause
    }
    @State private var position = ScrollPosition()
    @State private var scroll = ScrollHandle()
    @State private var viewport: CGFloat = 0
    var day: Day
    /// What is covered at the bottom: the bar, or half the screen while a block is being made.
    var foot: CGFloat

    private var scale: CGFloat { min(max(type, 0.9), 2) }
    /// How tall an hour is here, decided as the day opens. Then it only grows, when something short is put in it: ending a block, taking one
    /// away or holding one under the finger never move the rest of the day.
    @State private var points: CGFloat?
    private var hour: CGFloat { (points ?? HourScale.points(for: own.map(length))) * scale }
    private var own: [Block] { model.saved.blocks(on: day, model.calendar).filter { !$0.isEvent } }
    private func length(_ b: Block) -> TimeInterval { b.end.timeIntervalSince(b.start) }
    /// The short one that asks for taller hours, among what is still to be done: what was ended early is short by accident.
    private var short: [Block] { own.filter { $0.phase(at: model.now) != .done && length($0) >= 600 && length($0) < HourScale.short } }
    private var gutter: CGFloat { 60 * min(scale, 1.35) }

    var body: some View {
        let blocks = model.blocks(day), first = 0, isToday = day == model.today
        VStack(spacing: 0) {
        pinned.accessibilityHidden(model.day != day)
        ScrollView {
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    Color.clear.background(ScrollFinder(handle: scroll))
                    labels(first)
                    empty(first)
                    gaps(first)
                    grid(blocks, first)
                    ghost(first)
                    if isToday { nowLine(blocks, first) }
                }
                .frame(height: CGFloat(24 - first) * hour + 8).padding(.leading, gutter).padding(.trailing, 16).padding(.top, 10)
            }.padding(.bottom, model.sheet == .plan ? max(460, foot + 40) : 150).accessibilityHidden(model.day != day) // The days at the sides are loaded, not read.
        }
        .scrollIndicators(.hidden).scrollEdgeEffectHidden(true, for: .top).scrollPosition($position).scrollDisabled(model.held != nil).scrollClipDisabled(false)
        // Under the bar and under a sheet the day goes out, or its words and colours would show through the glass.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 18); Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 36); Color.clear.frame(height: max(0, foot - 18))
            }.animation(Move.smooth, value: foot)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewport = $0 }
        // Before it is first drawn: a turn later, the day came in from midnight for a frame.
        .onAppear { points = points ?? HourScale.points(for: own.map(length)); position = ScrollPosition(y: top(model.target.flatMap { $0.day == day ? $0.hour : nil } ?? model.opening(day), first)) }
        .onChange(of: short.map { "\($0.id) \(length($0))" }) { grow() }
        .onChange(of: model.target) { if let t = model.target, t.day == day { go(to: t.hour, first, animated: t.animated) } }
        .accessibilityIdentifier(model.day == day ? "horas" : "horas-\(day)")
        }
    }

    /// All at once, and what he is looking at stays where it was: the block that asks for it, or the hour at the top if it is out of sight
    /// (it came from the Mac, or went to another day).
    private func grow() {
        guard let least = short.min(by: { length($0) < length($1) }), case let wanted = HourScale.points(for: [length(least)]), wanted * scale > hour + 0.5 else { return }
        let at = scroll.view?.contentOffset.y, top = at ?? 0, block = y(least.start.hour, 0) + 10, seen = block >= top && block < top + viewport - foot
        let down = (seen ? CGFloat(least.start.hour) : max(0, top - 10) / hour) * (wanted * scale - hour)
        var once = Transaction(animation: nil); once.disablesAnimations = true
        withTransaction(once) { points = wanted; if let at { position = ScrollPosition(y: max(0, at + down)) } }
    }
    private func y(_ h: Double, _ first: Int) -> CGFloat { CGFloat(h - Double(first)) * hour }
    /// Leaves that hour 52 pt under the top, like the prototype.
    private func go(to h: Double, _ first: Int, animated: Bool) {
        guard animated else { position = ScrollPosition(y: top(h, first)); return }
        DispatchQueue.main.async { let top = top(h, first); withAnimation(Move.smooth) { position.scrollTo(y: top) } }
    }
    private func top(_ h: Double, _ first: Int) -> CGFloat { whole(max(0, y(h, first) + 10 - 52), first) }
    /// A little higher if the edge would cut a block or an hour in two; the same place if the block began too long ago.
    private func whole(_ wanted: CGFloat, _ first: Int) -> CGFloat {
        let things = model.blocks(day).map { (top: y($0.start.hour, first) + 10, bottom: y($0.start.hour + $0.projectedEnd(at: model.now).timeIntervalSince($0.start) / 3600, first) + 10) }
            + (first..<24).map { (top: y(Double($0), first) + 2, bottom: y(Double($0), first) + 18) }
        return EdgeRule.whole(wanted, things: things, most: model.sheet == .plan ? 40 : max(viewport, 400) * 0.3)
    }

    /// Always in sight, like the all-day events of Calendar: what did not reach the Mac, birthdays and dates.
    @ViewBuilder private var pinned: some View {
        let all = dayNotices, dates = all.filter { model.agenda.task($0.id) == nil }, due = all.filter { model.agenda.task($0.id) != nil }
        if !all.isEmpty || !model.failures.isEmpty || model.trouble != nil || model.waiting != nil || NoticeState.shared.failing {
            VStack(alignment: .leading, spacing: 0) {
                if let trouble = model.trouble { Label(trouble, systemImage: "exclamationmark.icloud").font(.subheadline).foregroundStyle(.orange).padding(.vertical, 6).padding(.horizontal, 20) }
                // It goes on by itself: said in grey, where what is not up to date is looked for, and gone when it is done.
                if let waiting = model.waiting { Label("\(waiting). Lo último que cambiaste aún no ha llegado.", systemImage: "clock").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 6).padding(.horizontal, 20).accessibilityIdentifier("esperando") }
                if NoticeState.shared.failing {
                    HStack { Label("Los avisos no están saliendo.", systemImage: "bell.slash").foregroundStyle(.orange); Spacer(); Button("Ajustes") { open(URL(string: UIApplication.openNotificationSettingsURLString)!) } }
                        .font(.subheadline).padding(.vertical, 6).padding(.horizontal, 20).accessibilityIdentifier("avisos-fallan")
                }
                ForEach(model.failures) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.title).font(.subheadline.weight(.semibold))
                        Text("No ha llegado al Mac. \(f.reason)").font(.footnote).foregroundStyle(.orange)
                        HStack { if f.again { Button("Repetir") { model.answer(f, retry: true) } }; Button("Descartar") { model.answer(f, retry: false) } }.buttonStyle(.bordered).controlSize(.small).padding(.vertical, 6)
                    }.padding(.top, 6).padding(.horizontal, 20)
                }
                ForEach(dates.filter(\.plan)) { PlanHead(notice: $0, gutter: gutter, shown: model.day == day) }
                ForEach(dates.filter { !$0.plan }) { row($0, symbol: $0.urgent ? "gift" : "bell") }
                // All that is due that day, in one line that opens the list. Its circle completes the first, and the next one comes.
                if let first = due.first {
                    Button {
                        // What has another day is under «Más tarde»: it is there to be seen.
                        if day > model.today { UserDefaults.standard.set(true, forKey: "mas-tarde") }
                        model.tab = .tasks
                    } label: { row(first, symbol: nil, detail: due.count > 1 ? "y \(due.count - 1) más" : nil).opacity(model.leaving.contains(first.id) ? 0.4 : 1) }.buttonStyle(.plain).accessibilityIdentifier(model.day == day ? "vencen" : "vencen-\(day)")
                        .overlay(alignment: .leading) {
                            Button { if let task = model.agenda.task(first.id) { model.finish(task) } } label: { Check(on: model.leaving.contains(first.id), ring: .quiet.opacity(0.7)).imageScale(.large).frame(width: gutter - 10, alignment: .trailing).padding(.trailing, 12).frame(minHeight: 44).contentShape(.rect) }
                                .buttonStyle(.plain).accessibilityLabel("Completar \(first.title)").accessibilityIdentifier(model.day == day ? "vence-hecha" : "vence-hecha-\(day)")
                        }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 4).dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }
    private var dayNotices: [DayNotice] { model.drawn.notices(on: day, now: model.now, model.calendar) }
    private func row(_ n: DayNotice, symbol: String?, detail: String? = nil) -> some View {
        // On the grid of the day under it: the symbol where the hours end and the words where the blocks' words begin.
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Image(systemName: symbol ?? "circle").opacity(symbol == nil ? 0 : 1).foregroundStyle(.secondary).frame(width: gutter - 10, alignment: .trailing).accessibilityHidden(true)
            Text(n.title).lineLimit(scale > 1.4 ? 3 : 1).padding(.leading, 24)
            Spacer(minLength: 8)
            Text(detail ?? n.detail).foregroundStyle(n.urgent ? .orange : .secondary).fixedSize()
        }.contentTransition(.identity).padding(.trailing, 30).font(.subheadline).padding(.vertical, 4).contentShape(.rect).accessibilityElement(children: .combine) // One title gives way to the next at once: fading, both were read together.
    }
    /// Twenty-four small texts: one tall drawing would keep three megabytes of empty pixels for each day.
    private func labels(_ first: Int) -> some View {
        ForEach(first..<24, id: \.self) { h in
            if !model.nowCovers(day.at(minutes: h * 60, model.calendar)) {
                Text("\(h):00").font(.system(size: 12 * min(scale, 1.35)).monospacedDigit()).foregroundStyle(Color.quiet)
                    .frame(width: gutter - 22, height: 18, alignment: .trailing).offset(x: 12 - gutter, y: y(Double(h), first) - 9)
            }
        }.accessibilityHidden(true)
    }
    private func nowLine(_ blocks: [Block], _ first: Int) -> some View {
        let busy = blocks.contains { $0.start <= model.now && $0.projectedEnd(at: model.now) > model.now }
        return ZStack(alignment: .topLeading) {
            // The brightest thing of the column: now is found before anything else.
            Text(model.now.clock).font(.system(size: 13 * min(scale, 1.35), weight: .bold).monospacedDigit()).contentTransition(.numericText()).fixedSize().foregroundStyle(.black)
                .frame(width: gutter - 11, height: 22 * min(scale, 1.35)).background(Color.ink, in: .capsule).offset(x: 6 - gutter, y: -11 * min(scale, 1.35))
            Capsule().fill(.white).frame(height: 2).offset(y: -1).opacity(busy ? 0 : 1)
        }.offset(y: y(model.now.hour, first)).allowsHitTesting(false).accessibilityHidden(true)
    }

    /// Any other free hour can be tapped too: before eight, or a corner under half an hour.
    private func empty(_ first: Int) -> some View {
        Color.clear.contentShape(.rect).onTapGesture { place in
            let quarter = Int((place.y / hour + CGFloat(first)) * 4), start = day.at(minutes: quarter / 2 * 30, model.calendar)
            if start >= model.now, start < day.end(model.calendar) { model.openPlan(at: start) }
        }.accessibilityHidden(true)
    }
    private func gaps(_ first: Int) -> some View {
        let all = model.agenda.alone == true ? [] : model.gaps(day)
        return ForEach(all, id: \.end) { gap in
            let height = max(10, gap.duration / 3600 * hour - 3)
            let hour_ = hour
            GapMenu(gap: gap, words: gap == all.first ? "\(Spanish.duration(gap.duration)) libre" : nil, height: height, scale: scale,
                    open: { [model] length in model.openPlan(at: gap.start, length: length) }).equatable()
                .frame(height: min(height, max(44, 2 * hour_)), alignment: .top).offset(y: y(gap.start.hour, first) + 1.5)
                .accessibilityLabel("Hueco de \(gap.start.clock) a \(gap.end.clock)").accessibilityValue("\(Spanish.spokenDuration(gap.duration)) \(gap.duration == 3600 ? "libre" : "libres")").accessibilityHint("Crea un bloque ahí").accessibilityIdentifier("hueco-\(gap.start.clock)")
                .transition(.opacity)
        }
    }
    /// Where the block being made falls.
    @ViewBuilder private func ghost(_ first: Int) -> some View {
        if model.sheet == .plan, let plan = model.plan, Day(plan.start, model.calendar) == day, plan.id.flatMap({ model.saved.block($0) })?.work == nil {
            let h = min(20, plan.start.hour), height = max(20 * scale, plan.length / 3600 * hour - gap(plan.length))
            Text("Aquí, \(Spanish.duration(plan.length))").font(.system(size: 15 * scale, weight: .semibold)).foregroundStyle(Color.over(h)).padding(.horizontal, 14)
                .frame(maxWidth: .infinity, alignment: .leading).frame(height: height)
                .background { RoundedRectangle(cornerRadius: height < 34 * scale ? 10 : 16, style: .continuous).fill(Color.hour(h)).shadow(color: .hour(h).opacity(0.6), radius: 21) }
                .offset(y: y(plan.start.hour, first) + gap(plan.length) / 2).animation(Move.smooth, value: plan.start).animation(Move.smooth, value: plan.length).transition(.opacity).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    /// The same air between every two blocks; what lasts less than half an hour cannot spare it.
    private func gap(_ length: TimeInterval) -> CGFloat { length < 1800 ? 3 : 6 }
    /// Only the last piece keeps the live ID, the checklist and the controls.
    private func pieces(_ source: [Block]) -> (blocks: [Block], gaps: [String: BreakSelection]) {
        var result: [Block] = [], gaps: [String: BreakSelection] = [:]
        let now = model.now
        for block in source {
            guard let work = block.work else { result.append(block); continue }
            var cursor = work.start
            let cuts = work.pauses.filter { ($0.end ?? now).timeIntervalSince($0.start) >= 300 }
            guard !cuts.isEmpty else { result.append(block); continue }
            for cut in cuts {
                let key = "pause:\(block.id):\(Int(cut.start.timeIntervalSince1970.rounded()))"
                if cut.start > cursor {
                    var part = Work(start: cursor, pauses: work.pauses.filter { $0.start >= cursor && $0.start < cut.start }, end: cut.start)
                    part.stretches = work.stretches?.filter { $0.start >= cursor.addingTimeInterval(-0.5) && $0.start < cut.start }
                    result.append(Block(id: "before:" + key, title: block.title, start: cursor, end: cut.start, work: part))
                }
                let end = cut.end ?? now
                if !source.contains(where: { $0.id.hasPrefix("session:pause:") && abs($0.start.timeIntervalSince(cut.start)) < 1 }) {
                    gaps[key] = BreakSelection(owner: block.id, pause: cut)
                    result.append(Block(id: key, title: cut.name ?? "Pausa", start: cut.start, end: end, isEvent: true))
                }
                cursor = end
            }
            var tail = block
            tail.start = cursor
            tail.work?.stretches = work.stretches?.filter { $0.start >= cursor.addingTimeInterval(-0.5) }
            tail.work?.start = cursor
            tail.work?.counted = nil
            tail.work?.pauses.removeAll { $0.end != nil && $0.start < cursor }
            if tail.projectedEnd(at: now) > cursor { result.append(tail) }
        }
        return (result, gaps)
    }

    private func grid(_ source: [Block], _ first: Int) -> some View {
        let (blocks, gaps) = pieces(source)
        let places = DayColumns.assign(blocks.map { DaySlot(id: $0.id, start: $0.start, end: $0.projectedEnd(at: model.now)) })
        // Fit the compact rows backwards from the continuation. A five-minute pause
        // still needs one tappable line and must never cover the live controls.
        var tops: [String: CGFloat] = [:]
        for (index, block) in blocks.enumerated() where gaps[block.id] != nil {
            guard index + 1 < blocks.count else { continue }
            let next = blocks[index + 1]
            guard next.id == gaps[block.id]?.owner else { continue }
            let stop = y(next.start.hour, first)
            var limit = stop
            for i in stride(from: index, through: 0, by: -1) {
                let piece = blocks[i]
                guard gaps[piece.id] != nil || piece.id.hasPrefix("before:pause:") else { break }
                let duration = piece.end.timeIntervalSince(piece.start)
                let inset = gap(duration) / 2
                let top = min(y(piece.start.hour, first) + inset, limit - max(20 * scale, duration / 3600 * hour - 2 * inset) - inset)
                tops[piece.id] = top
                limit = top - inset
            }
        }
        let positions = tops
        func drawn(_ b: Block) -> ClosedRange<CGFloat> {
            let length = b.projectedEnd(at: model.now).timeIntervalSince(b.start) / 3600, top = positions[b.id] ?? (y(b.start.hour, first) + gap(length * 3600) / 2)
            return top...(top + max(20 * scale, length * hour - gap(length * 3600)))
        }
        // Only what is too low to be touched as it is asks for more; what shares its hours is at its side, not in its way.
        func free(_ b: Block) -> (up: CGFloat, down: CGFloat) {
            let own = drawn(b); guard own.upperBound - own.lowerBound < 44 else { return (.infinity, .infinity) }
            return TouchRoom.free(own, among: blocks.filter { other in other.id != b.id && (places[other.id]?.of == 1 || places[b.id]?.of == 1 || places[other.id]?.column == places[b.id]?.column) }.map(drawn))
        }
        return GeometryReader { room in
            ForEach(blocks) { block in
                let place = places[block.id] ?? .init(column: 0, of: 1), width = (room.size.width - CGFloat(place.of - 1) * 3) / CGFloat(place.of)
                let length = block.projectedEnd(at: model.now).timeIntervalSince(block.start) / 3600
                BlockView(block: block, width: width, height: max(20 * scale, length * hour - gap(length * 3600)), scale: scale, hour: hour, narrow: place.of > 1, free: free(block), scroll: scroll)
                    .overlay {
                        if let selection = gaps[block.id] {
                            Button {
                                pauseTitle = selection.pause.name ?? ""
                                editingPause = selection
                            } label: { Color.clear.contentShape(.rect) }
                            .accessibilityLabel("Editar pausa, " + block.title)
                        }
                    }
                    .frame(width: width).offset(x: CGFloat(place.column) * (width + 3), y: drawn(block).lowerBound)
                    .zIndex(model.held == block.id ? 3 : [.running, .paused].contains(block.phase(at: model.now)) ? 2 : 1)
                    .transition(.asymmetric(insertion: .modifier(active: Fall(on: true), identity: Fall(on: false)), removal: .opacity))
            }
        }
        .alert("Pausa", isPresented: Binding(get: { editingPause != nil }, set: { if !$0 { editingPause = nil } }), presenting: editingPause) { selection in
            TextField("¿Qué hiciste?", text: $pauseTitle)
            Button("Guardar") { model.describePause(selection.owner, selection.pause, pauseTitle, false) }
            if selection.pause.end != nil {
                Button("Registrar como trabajo") { model.describePause(selection.owner, selection.pause, pauseTitle, true) }
            }
            Button("Cancelar", role: .cancel) {}
        }
    }
}
/// A tap opens the multi-task block sheet at the gap; holding offers quick durations that open the sheet with that length.
private struct GapMenu: View, Equatable {
    private static let presets: [(minutes: Int, label: String)] = [(30, "30 min"), (60, "1 h"), (90, "1 h 30"), (120, "2 h"), (180, "3 h")]
    var gap: DateInterval
    var words: String?
    var height: CGFloat, scale: CGFloat
    var open: (TimeInterval?) -> Void
    nonisolated static func == (a: GapMenu, b: GapMenu) -> Bool { a.gap == b.gap && a.words == b.words && a.height == b.height && a.scale == b.scale }
    private var fitting: [(minutes: Int, label: String)] { Self.presets.filter { TimeInterval($0.minutes * 60) <= gap.duration + 1 } }
    private var wholeExtra: Bool { !fitting.contains { abs(TimeInterval($0.minutes * 60) - gap.duration) < 60 } && gap.duration >= 900 }
    var body: some View {
        Menu {
            Section("A las \(gap.start.clock)") {
                ForEach(fitting, id: \.minutes) { preset in
                    Button(preset.label) { open(TimeInterval(preset.minutes * 60)) }
                }
                if wholeExtra {
                    Button("Todo el hueco · \(Spanish.duration(gap.duration))") { open(gap.duration) }
                }
            }
        } label: {
            // The first one says what a gap is; the rest are the same black, and answer to the same touch.
            // A long gap says it where it starts, or it would be off screen.
            Color.clear.overlay(alignment: gap.duration > 7200 ? .topLeading : .leading) {
                if let words { Text(words).contentTransition(.identity).font(.system(size: 15 * scale)).foregroundStyle(.secondary).fixedSize().padding(.horizontal, 14).padding(.top, gap.duration > 7200 ? 16 * scale : 0).transition(.opacity) }
            }
                .contentShape(.rect.inset(by: -max(0, (44 - height) / 2)))
        } primaryAction: { open(nil) }
            .menuOrder(.fixed).menuStyle(.button).buttonStyle(.plain)
    }
}
/// A task falling into its hour.
private struct Fall: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View { content.scaleEffect(on ? 0.9 : 1).offset(y: on ? 70 : 0).opacity(on ? 0 : 1) }
}

/// The system scroll view under the hours, for the drag to follow it and push it at the edges.
@MainActor final class ScrollHandle { weak var view: UIScrollView? }
private struct ScrollFinder: UIViewRepresentable {
    var handle: ScrollHandle
    final class Finder: UIView {
        var handle: ScrollHandle?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            var up = superview
            while let v = up, !(v is UIScrollView) { up = v.superview }
            if let found = up as? UIScrollView { handle?.view = found }
        }
    }
    func makeUIView(context: Context) -> Finder { let v = Finder(); v.handle = handle; v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ view: Finder, context: Context) {}
}

/// Hold 0.22 s and drag. Before that the finger belongs to the scroll.
struct HoldAndDrag: UIGestureRecognizerRepresentable {
    var scroll: ScrollHandle, enabled: Bool
    var began: (_ inBlock: CGPoint) -> Void
    /// Vertical distance in the day, counting what it scrolled.
    var moved: (CGFloat) -> Void
    var ended: (_ cancelled: Bool) -> Void

    @MainActor final class Coordinator: NSObject {
        var origin: CGFloat = 0, link: CADisplayLink?, step: (() -> Void)?
        func start(_ body: @escaping () -> Void) {
            step = body; link = CADisplayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common)
        }
        @objc func tick() { step?() }
        func stop() { link?.invalidate(); link = nil; step = nil }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer(); g.minimumPressDuration = 0.22; g.allowableMovement = 8; return g
    }
    func updateUIGestureRecognizer(_ g: UILongPressGestureRecognizer, context: Context) { g.isEnabled = enabled }
    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        let c = context.coordinator, view = scroll.view
        switch g.state {
        case .began:
            c.origin = g.location(in: view).y
            began(context.converter.localLocation)
            let held = c.origin - (view?.contentOffset.y ?? 0)
            c.start { [weak g, weak view] in
                guard let g, let view else { return }
                // Near an edge the day comes along, if the finger is going there.
                let y = g.location(in: view).y - view.contentOffset.y, top = 70.0, low = view.bounds.height - 150
                let speed = y < min(top, held - 8) ? (y - top) / 10 : y > max(low, held + 8) ? (y - low) / 10 : 0
                guard speed != 0 else { return }
                let limit = max(0, view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom), next = min(limit, max(0, view.contentOffset.y + min(12, max(-12, speed))))
                if next != view.contentOffset.y { view.contentOffset.y = next; moved(g.location(in: view).y - c.origin) }
            }
        case .changed: moved(g.location(in: view).y - c.origin)
        case .ended: c.stop(); ended(false)
        case .cancelled, .failed: c.stop(); ended(true)
        default: break
        }
    }
}

/// A plan over the hours of each of its days: its name, in amber while it lacks something, and what has to be done for it.
private struct PlanHead: View {
    @Environment(DayModel.self) private var model
    var notice: DayNotice, gutter: CGFloat, shown: Bool
    @State private var all = false
    static let most = 4
    var body: some View {
        if let plan = model.drawn.plan(notice.id) {
            let open = model.drawn.pending(plan, at: model.now), tasks = all ? open : Array(open.prefix(open.count > Self.most + 1 ? Self.most : open.count))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(plan.title).font(.title3.weight(.bold)).foregroundStyle(open.isEmpty ? Color.ink : .amber).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if !notice.detail.isEmpty { Text(notice.detail).font(.subheadline).foregroundStyle(Color.second) }
                }.frame(minHeight: 34).contentShape(.rect).accessibilityElement(children: .combine).accessibilityIdentifier(shown ? "plan-\(plan.id)" : "plan-oculto")
                    .contextMenu { Button("Quitar del calendario", systemImage: "trash", role: .destructive) { model.remove(plan: plan) } }
                ForEach(tasks) { task in
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Button { model.finish(task) } label: { Check(on: model.leaving.contains(task.id), ring: .quiet.opacity(0.7)).font(.body).imageScale(.large).frame(width: gutter - 10, alignment: .trailing).padding(.trailing, 24).contentShape(.rect.inset(by: -6)) }.buttonStyle(.plain)
                            .accessibilityLabel("Completar \(task.title)").accessibilityIdentifier(shown ? "plan-hecha-\(task.id)" : "plan-hecha-oculta")
                        Button { model.openTask(task.id) } label: { Text(task.title).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }.buttonStyle(.plain)
                    }.padding(.leading, -20).frame(minHeight: 34).opacity(model.leaving.contains(task.id) ? 0.4 : 1)
                }
                if open.count > tasks.count { Button("y \(open.count - tasks.count) más") { withAnimation(Move.smooth) { all = true } }.font(.subheadline).foregroundStyle(Color.second).buttonStyle(.plain).frame(minHeight: 32) }
            }.padding(.horizontal, 20).padding(.bottom, 4)
        }
    }
}

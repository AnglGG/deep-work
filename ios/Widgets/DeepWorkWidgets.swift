import ActivityKit
import AppIntents
import PhoneCore
import SwiftUI
import WidgetKit

@main
struct DeepWorkWidgets: WidgetBundle {
    var body: some Widget { NowWidget(); BlockLiveActivity(); JottedLiveActivity(); CaptureControl(); DictateControl(); JotWidget() }
}

/// Listens from Control Centre, the lock screen or the action button, without opening anything.
struct DictateControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "local.angel.deepwork.hablar") {
            ControlWidgetButton(action: DictateIntent()) { Label("Apuntar hablando", systemImage: "mic.fill") }
        }.displayName("Apuntar hablando").description("Escucha, y cuando callas queda apuntado.")
    }
}

/// The field from the lock screen, one touch. Apart from «Ahora»: there iOS gives each widget one place to go, and that one already says what it says.
struct JotWidget: Widget {
    struct Always: TimelineProvider {
        struct Entry: TimelineEntry { var date: Date }
        func placeholder(in context: Context) -> Entry { Entry(date: .now) }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) { completion(Timeline(entries: [Entry(date: .now)], policy: .never)) }
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "local.angel.deepwork.apuntar.bloqueo", provider: Always()) { _ in
            Image(systemName: "square.and.pencil").font(.title2.weight(.semibold)).widgetAccentable().frame(maxWidth: .infinity, maxHeight: .infinity)
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }.widgetURL(URL(string: "deepwork://apuntar")).accessibilityLabel("Apuntar")
        }.configurationDisplayName("Apuntar").description("Un toque y a escribir.").supportedFamilies([.accessoryCircular])
    }
}

/// Opens the field from Control Centre, the lock screen or the action button.
struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "local.angel.deepwork.apuntar") {
            ControlWidgetButton(action: OpenCaptureIntent()) { Label("Apuntar", systemImage: "square.and.pencil") }
        }.displayName("Apuntar").description("Abre Deep Work con el campo listo.")
    }
}

// MARK: Now and next

struct NowEntry: TimelineEntry {
    var date: Date, glance: Glance
    var now: Date { Place.now(date) }
}
struct NowProvider: TimelineProvider {
    private func entry(_ agenda: Agenda?, _ date: Date) -> NowEntry { NowEntry(date: date, glance: Glance(agenda, at: Place.now(date), Place.calendar)) }
    func placeholder(in context: Context) -> NowEntry { entry(.sample(now: Place.now, Place.calendar), Date()) }
    func getSnapshot(in context: Context, completion: @escaping (NowEntry) -> Void) { completion(entry(try? Place.store.read(), Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NowEntry>) -> Void) {
        // The system asks again when it can: every few minutes is as soon as it allows.
        guard let agenda = try? Place.store.read() else { return completion(Timeline(entries: [entry(nil, Date())], policy: .after(Date().addingTimeInterval(300)))) }
        let now = Place.now, day = Day(now, Place.calendar)
        // One entry each time something starts or ends; the countdown and the bar move by themselves.
        let edges = Set(agenda.blocks(on: day, Place.calendar).flatMap { [$0.start, $0.end] }).filter { $0 > now }.sorted()
        completion(Timeline(entries: [entry(agenda, Date())] + edges.map { entry(agenda, Place.real($0)) }, policy: .after(Place.real(day.end(Place.calendar)))))
    }
}
struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "local.angel.deepwork.ahora", provider: NowProvider()) { NowView(entry: $0).containerBackground(.black, for: .widget) }
            .configurationDisplayName("Ahora").description("Lo de ahora y lo siguiente.").supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline]).contentMarginsDisabled()
    }
}
struct NowView: View {
    @Environment(\.widgetFamily) private var family
    var entry: NowEntry
    private var phase: Phase? { if case .now(let block, _) = entry.glance { block.phase(at: entry.now) } else { nil } }

    var body: some View {
        if entry.glance == .unread {
            // The system's own blanks, over a block that is nobody's.
            content(.next(Block(title: "Bloque de trabajo", start: entry.now, end: entry.now, isEvent: true))).redacted(reason: .placeholder)
                .accessibilityElement(children: .ignore).accessibilityLabel("Tu día, sin leer todavía")
        } else { content(entry.glance) }
    }
    @ViewBuilder private func content(_ glance: Glance) -> some View {
        switch family {
        case .accessoryInline:
            switch glance {
            case .now(let block, _): Text("\(block.title), hasta las \(block.projectedEnd(at: entry.now).clock)")
            case .next(let next): Text("\(next.start.clock) \(next.title)")
            case .free(let pending): Text(tasks(pending))
            case .alone, .unread: Text("Abre Deep Work")
            }
        case .accessoryRectangular: rectangular(glance)
        default: home(glance).widgetURL(URL(string: "deepwork://hoy"))
        }
    }
    private func tasks(_ n: Int) -> String { n == 1 ? "1 tarea" : "\(n) tareas" }
    @ViewBuilder private func time(_ block: Block, _ size: CGFloat, _ weight: Font.Weight = .light) -> some View {
        Group {
            if phase == .running { Text(timerInterval: entry.date...max(entry.date, Place.real(block.end)), countsDown: true) }
            else if phase == .paused { Text("En pausa") }
            else { Text("hasta \(block.end.clock)") }
        }.font(.system(size: phase == .running ? size : size * 0.62, weight: weight).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
    }
    private func rectangular(_ glance: Glance) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            switch glance {
            case .now(let block, let next):
                Text(block.title).font(.headline).lineLimit(1)
                time(block, 22, .regular)
                if let next { Text("\(next.start.clock) \(next.title)").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            case .next(let next): Text(next.title).font(.headline).lineLimit(1); Text("a las \(next.start.clock)").font(.body)
            case .free(let pending): Text("Nada más hoy").font(.headline); Text(tasks(pending)).font(.body).foregroundStyle(.secondary)
            case .alone, .unread: Text("Abre Deep Work").font(.headline); Text("para ver tu día").font(.body).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func home(_ glance: Glance) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch glance {
            case .now(let block, let next):
                HStack(spacing: 8) { card(block); if family == .systemMedium, phase == .running || phase == .paused { buttons } }
                if let next {
                    HStack(spacing: 6) {
                        Text(next.title).foregroundStyle(next.isEvent ? Color.second : .hour(next.start.hour)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(next.start.clock).monospacedDigit().foregroundStyle(Color.second)
                    }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 6)
                }
            case .next(let next): card(next)
            case .free(let pending): words("Nada más hoy", tasks(pending))
            case .alone, .unread: words("Abre Deep Work", "para ver tu día")
            }
        }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
    private func words(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink); Text(detail).font(.system(size: 14)).foregroundStyle(Color.second) }
    }
    /// The same block as in the day: filled up to now, outline for the rest.
    private func card(_ block: Block) -> some View {
        let live = phase == .running || phase == .paused, shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let from = block.start.hour, to = from + block.projectedEnd(at: entry.now).timeIntervalSince(block.start) / 3600
        return VStack(alignment: .leading, spacing: 0) {
            Text(block.title).font(.system(size: 16, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.75).foregroundStyle(block.isEvent ? Color.second : live ? .ink : .hour(from))
            Spacer(minLength: 2)
            if phase == nil { Text("a las \(block.start.clock)").font(.system(size: 20, weight: .light)) } else { time(block, 32).foregroundStyle(Color.ink) }
            if live {
                let state = BlockActivity.state(block)
                Group {
                    if phase == .running { ProgressView(timerInterval: min(state.start, state.end)...state.end, countsDown: false, label: {}, currentValueLabel: {}) }
                    else { ProgressView(value: block.workedTime(at: entry.now), total: block.workedTime(at: entry.now) + block.remaining(at: entry.now)) }
                }.tint(Color.hour(min(20, entry.now.hour))).padding(.top, 6)
            }
        }.foregroundStyle(Color.ink).padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(block.isEvent ? Color.surface : live ? Color(hex: 0x161618) : .black, in: shape)
            .overlay { if !block.isEvent { shape.strokeBorder(LinearGradient.sky(from, to), lineWidth: 2) } }
    }
    private var buttons: some View {
        VStack(spacing: 8) {
            Button(intent: PauseBlockIntent()) { Image(systemName: phase == .paused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity, maxHeight: .infinity) }.background(Color(hex: 0x323235), in: .rect(cornerRadius: 16)).foregroundStyle(Color.ink).accessibilityLabel(phase == .paused ? "Seguir" : "Pausar")
            Button(intent: FinishBlockIntent()) { Image(systemName: "stop.fill").frame(maxWidth: .infinity, maxHeight: .infinity) }.background(Color(hex: 0x323235), in: .rect(cornerRadius: 16)).foregroundStyle(Color.ink).accessibilityLabel("Terminar")
        }.buttonStyle(.plain).frame(width: 56)
    }
}

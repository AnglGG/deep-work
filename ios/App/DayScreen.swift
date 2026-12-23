import PhoneCore
import SwiftUI

/// The whole app: the day, the list and, apart, writing something down. Every part is the system's; the hours are ours.
struct RootView: View {
    @Environment(DayModel.self) private var model
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        @Bindable var model = model
        TabView(selection: Binding { model.tab } set: { if $0 == .capture { model.openCapture() } else { if $0 == .day, model.tab == .day { model.show(model.today) }; model.tab = $0 } }) {
            Tab("Día", systemImage: "calendar.day.timeline.left", value: DayModel.Tab.day) { DayScreen() }.accessibilityIdentifier("dia")
            // The badge says what cannot wait, not how much there is.
            Tab("Tareas", systemImage: "checklist", value: DayModel.Tab.tasks) { TasksScreen() }.badge(model.urgent).accessibilityIdentifier("lista")
            Tab("Apuntar", systemImage: "plus", value: DayModel.Tab.capture, role: .prominent) { Color.clear }.accessibilityIdentifier("apuntar")
        }
        .tabViewBottomAccessory(isEnabled: model.toast != nil) { if let toast = model.toast { ToastView(toast: toast) } }
        .sheet(item: $model.sheet, onDismiss: model.closed) { sheet in
            switch sheet {
            case .capture: CaptureView(agenda: model.saved, now: model.now, link: .constant(nil), cancel: model.close, save: model.save, draft: Place.shared)
            case .task(let id): if let task = model.saved.task(id) { TaskSheet(task: task) }
            case .plan: if model.plan != nil { BlockSheet() }
            }
        }
        .onChange(of: undoManager, initial: true) { model.system = undoManager }
    }
}

struct DayScreen: View {
    @Environment(DayModel.self) private var model
    @State private var page: Day?

    var body: some View {
        let first = model.today.monday(model.calendar).adding(-56, model.calendar)
        NavigationStack {
            VStack(spacing: 0) {
                WeekStrip()
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(0..<245, id: \.self) { n in let day = first.adding(n, model.calendar); HoursView(day: day).containerRelativeFrame(.horizontal).id(day) }
                    }.scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging).scrollPosition(id: $page).scrollIndicators(.hidden).scrollEdgeEffectHidden(true).scrollDisabled(model.held != nil)
                .ignoresSafeArea(edges: .bottom)
            }
            .background(.black)
            .navigationTitle(Spanish.title(model.day, model.calendar)).navigationSubtitle(Spanish.month(model.day)).toolbarTitleDisplayMode(.inlineLarge).toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbar { if model.day != model.today { ToolbarItem(placement: .topBarTrailing) { Button("Hoy") { model.show(model.today) }.accessibilityIdentifier("hoy") } } }
        }
        .onAppear { page = model.day }
        .onChange(of: page) { if let page, page != model.day { model.day = page } }
        .onChange(of: model.day) { old, new in
            guard page != new else { return }
            withAnimation(abs(new.days(since: old, model.calendar)) == 1 ? Move.smooth : nil) { page = new }
        }
    }
}

/// What just happened, where Music has its player.
struct ToastView: View {
    @Environment(DayModel.self) private var model
    var toast: DayModel.Toast
    var body: some View {
        HStack {
            Text(toast.text).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            if toast.undo != nil { Button("Deshacer") { model.undo() }.fontWeight(.semibold).buttonStyle(.plain).frame(minHeight: 44).contentShape(.rect).accessibilityIdentifier("deshacer") }
        }.font(.subheadline).dynamicTypeSize(...DynamicTypeSize.xxLarge).padding(.horizontal, 20)
    }
}

/// Seven days with their number, like Calendar, and under each one its day in small. Swiping shows other weeks.
struct WeekStrip: View {
    @Environment(DayModel.self) private var model
    @State private var week: Day?
    var body: some View {
        let first = model.today.monday(model.calendar)
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(-8..<27) { n in
                    let monday = first.adding(n * 7, model.calendar)
                    HStack(spacing: 0) { ForEach(0..<7) { DayCell(day: monday.adding($0, model.calendar)) } }
                        .padding(.horizontal, 8).containerRelativeFrame(.horizontal).id(monday)
                }
            }.scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging).scrollPosition(id: $week).scrollIndicators(.hidden).scrollEdgeEffectHidden(true).frame(height: 72)
        .onAppear { week = model.day.monday(model.calendar) }
        .onChange(of: model.day) { withAnimation(Move.smooth) { week = model.day.monday(model.calendar) } }
        .dynamicTypeSize(...DynamicTypeSize.xLarge).accessibilityElement(children: .contain).accessibilityLabel("Semana")
    }
}
private struct DayCell: View {
    @Environment(DayModel.self) private var model
    var day: Day
    var body: some View {
        let on = day == model.day, today = day == model.today, blocks = model.blocks(day), hour = model.now.hour
        Button { model.show(day) } label: {
            VStack(spacing: 3) {
                Text(["L", "M", "X", "J", "V", "S", "D"][day.weekday(model.calendar) - 1]).font(.caption2.weight(.semibold)).foregroundStyle(day.weekday(model.calendar) > 5 ? .secondary : .primary)
                Text("\(day.day)").font(.title3.weight(on ? .semibold : .regular))
                    .foregroundStyle(on ? (today ? Color.over(hour) : .black) : today ? .hour(max(8, min(20, hour))) : .primary)
                    .frame(width: 36, height: 36).background(on ? (today ? Color.hour(hour) : .white) : .clear, in: .circle)
                Canvas { context, size in
                    for block in blocks {
                        let start = max(8, block.start.hour), length = min(24 - start, block.end.timeIntervalSince(block.start) / 3600)
                        guard length > 0 else { continue }
                        context.fill(Path(roundedRect: CGRect(x: (start - 8) / 16 * size.width, y: 0, width: max(2, length / 16 * size.width - 1), height: size.height), cornerRadius: 1.5), with: .color(block.isEvent ? .quiet : .hour(start + length / 2)))
                    }
                }.frame(width: 32, height: 3)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
        }.buttonStyle(.plain)
            .accessibilityLabel(Spanish.title(day, model.calendar) + (today ? ", hoy" : "")).accessibilityValue(blocks.isEmpty ? (model.agenda.alone == true ? "" : "Libre") : blocks.count == 1 ? "1 bloque" : "\(blocks.count) bloques")
            .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("dia-\(day)")
    }
}

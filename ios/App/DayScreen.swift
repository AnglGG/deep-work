import PhoneCore
import SwiftUI

/// The whole app: the day, the list and, apart, writing something down. Every part is the system's; the hours are ours.
struct RootView: View {
    @Environment(DayModel.self) private var model
    @Environment(\.undoManager) private var undoManager
    /// A panel is still on screen, also while it goes away: nothing can be asked over it.
    @State private var covered = false

    var body: some View {
        @Bindable var model = model
        let asks = NoticeState.shared.wanted && !covered && model.sheet == nil
        TabView(selection: Binding { model.tab } set: { if $0 == .capture { model.openCapture() } else { if $0 == .day, model.tab == .day { model.show(model.today) }; model.tab = $0 } }) {
            Tab("Día", systemImage: "calendar.day.timeline.left", value: DayModel.Tab.day) { DayScreen() }.accessibilityIdentifier("dia")
            // The badge says what cannot wait, not how much there is.
            Tab("Tareas", systemImage: "checklist", value: DayModel.Tab.tasks) { TasksScreen() }.badge(model.urgent).accessibilityIdentifier("lista")
            Tab("Buscar", systemImage: "magnifyingglass", value: DayModel.Tab.search, role: .search) { SearchScreen() }.accessibilityIdentifier("buscar")
            Tab("Apuntar", systemImage: "plus", value: DayModel.Tab.capture, role: .prominent) { Color.clear }.accessibilityIdentifier("apuntar")
        }
        .tabViewBottomAccessory(isEnabled: model.toast != nil) { if let toast = model.toast { ToastView(toast: toast) } }
        .sheet(item: $model.sheet, onDismiss: { covered = model.sheet != nil; model.closed() }) { sheet in
            switch sheet {
            case .capture: JotView(agenda: model.saved, now: model.now, session: $model.session, recent: model.recent, typed: model.typed, done: model.close, takeBack: model.takeBack, leave: model.leaveCapture, undo: model.undo, speak: model.speak, hearing: model.hearing, levels: model.levels, asSaid: model.asSaid)
            case .task(let id): if let task = model.saved.task(id) { TaskSheet(task: task) }
            case .later(let id): if let task = model.saved.task(id) { LaterSheet(task: task) }
            case .free(let id): if let one = model.saved.free?.first(where: { $0.id == id }) { FreeSheet(one: one) }
            case .plan: if model.plan != nil { BlockSheet() }
            }
        }
        .onChange(of: model.sheet) { if model.sheet != nil { covered = true } }
        .alert("¿Te aviso cuando sea la hora?", isPresented: Binding { asks } set: { if !$0 { NoticeState.shared.wanted = false } }) {
            Button("Avisarme") { Task { await Notices.shared.answer(true) } }.keyboardShortcut(.defaultAction)
            Button("Ahora no", role: .cancel) { Task { await Notices.shared.answer(false) } }
        } message: { Text("A la hora de cada bloque, un minuto antes de cada reunión y con lo que vence ese día.") }
        .onChange(of: undoManager, initial: true) { model.system = undoManager }
    }
}

struct DayScreen: View {
    @Environment(DayModel.self) private var model
    @State private var page: Day?
    /// What the bar covers at the bottom, and the whole height.
    @State private var foot = [CGFloat](repeating: 0, count: 2)

    var body: some View {
        let first = model.today.monday(model.calendar).adding(-56, model.calendar)
        NavigationStack {
            VStack(spacing: 0) {
                WeekStrip()
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(0..<245, id: \.self) { n in let day = first.adding(n, model.calendar); HoursView(day: day, foot: model.sheet == .plan ? foot[1] * 0.53 : foot[0]).containerRelativeFrame(.horizontal).id(day) }
                    }.scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging).scrollPosition(id: $page).scrollIndicators(.hidden).scrollEdgeEffectHidden(true).scrollDisabled(model.held != nil)
                .ignoresSafeArea(edges: .bottom)
            }
            .background(.black).onGeometryChange(for: [CGFloat].self) { [$0.safeAreaInsets.bottom, $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom] } action: { foot = $0 }
            .navigationTitle(Spanish.title(model.day, model.calendar)).toolbarTitleDisplayMode(.inlineLarge).toolbarBackgroundVisibility(.hidden, for: .navigationBar)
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
    @Environment(\.dynamicTypeSize) private var type
    var toast: DayModel.Toast
    var body: some View {
        HStack {
            Text(toast.text).lineLimit(2).minimumScaleFactor(type.isAccessibilitySize ? 0.6 : 0.8)
            Spacer(minLength: 8)
            if toast.undo != nil { Button("Deshacer") { model.undo() }.fontWeight(.semibold).buttonStyle(.plain).frame(minHeight: 44).contentShape(.rect).accessibilityIdentifier("deshacer") }
        }.font(.subheadline).dynamicTypeSize(...DynamicTypeSize.xxLarge).padding(.horizontal, 20)
    }
}

/// Seven days with their number, like Calendar. Swiping shows other weeks.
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
        .scrollTargetBehavior(.paging).scrollPosition(id: $week).scrollIndicators(.hidden).scrollEdgeEffectHidden(true).fixedSize(horizontal: false, vertical: true)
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
                // How the day is before opening it: its blocks, in the colour of their hour.
                HStack(spacing: 3) { ForEach(blocks.filter { !$0.isEvent }.prefix(4)) { Circle().fill(Color.hour($0.start.hour)).frame(width: 5, height: 5) } }.frame(height: 6)
                // What takes whole days is one line over all of them.
                let plan = model.plan(on: day)
                UnevenRoundedRectangle(topLeadingRadius: plan?.day == day ? 2 : 0, bottomLeadingRadius: plan?.day == day ? 2 : 0, bottomTrailingRadius: plan?.last == day ? 2 : 0, topTrailingRadius: plan?.last == day ? 2 : 0)
                    .fill(plan.map { model.agenda.pending($0, at: model.now).isEmpty ? Color.quiet : .amber } ?? .clear).frame(height: 4)
                    .padding(.leading, plan?.day == day ? 10 : 0).padding(.trailing, plan?.last == day ? 10 : 0)
            }.frame(maxWidth: .infinity).padding(.vertical, 4).contentShape(.rect).transaction(value: on) { $0.animation = nil } // Fading, the number went through black on black.
        }.buttonStyle(.plain)
            .accessibilityLabel(Spanish.title(day, model.calendar) + (today ? ", hoy" : "")).accessibilityValue((model.plan(on: day).map { $0.title + ", " } ?? "") + (blocks.isEmpty ? (model.agenda.alone == true ? "" : "Libre") : blocks.count == 1 ? "1 bloque" : "\(blocks.count) bloques"))
            .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("dia-\(day)")
    }
}

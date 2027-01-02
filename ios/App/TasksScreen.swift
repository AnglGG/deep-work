import PhoneCore
import SwiftUI
import TasksDomain

/// What there is to do, like a list of Reminders. The circle completes, a swipe gives it an hour or deletes it, a tap opens it.
struct TasksScreen: View {
    @Environment(DayModel.self) private var model
    @AppStorage("mas-tarde") private var unfolded = false

    var body: some View {
        // What his life asks for goes before what he has to do.
        let all = model.agenda.front(now: model.now, model.calendar), front = all.rows, later = all.later
        let tasks = model.listed.filter { !all.tasks.contains($0.id) }
        // As on the Mac: where each one stands, and in each place by priority and by day.
        let shown = Set(tasks.map(\.id)), board = model.board.mapValues { $0.filter { shown.contains($0.id) } }, doing = board[.doing] ?? [], next = board[.next] ?? []
        let after = model.drawn.later(at: model.now, model.calendar).map { var group = $0; group.tasks.removeAll { !shown.contains($0.id) }; return group }.filter { !$0.tasks.isEmpty }
        let unclear = model.unclear
        // With nothing of his left to do, the first ones of nobody's.
        let offered = tasks.isEmpty && model.agenda.alone != true ? Array(model.agenda.nobodys(backlog: false).prefix(3)) : []
        NavigationStack {
            if model.showsFree, model.agenda.free != nil { FreeList() } else { List {
                if !unclear.isEmpty { ClearUp(list: unclear) }
                ForEach(Array(front.enumerated()), id: \.element.id) { i, row in
                    FrontCell(row: row).padding(.horizontal, 8).listRowInsets(.vertical, 6)
                        .listRowBackground(UnevenRoundedRectangle(topLeadingRadius: i == 0 ? 16 : 0, bottomLeadingRadius: i == front.count - 1 ? 16 : 0, bottomTrailingRadius: i == front.count - 1 ? 16 : 0, topTrailingRadius: i == 0 ? 16 : 0, style: .continuous).fill(Color.surface).padding(.horizontal, 12))
                        .listRowSeparator(.hidden)
                }
                if !doing.isEmpty {
                    heading("En curso", first: front.isEmpty, .doing)
                    ForEach(doing) { task in
                        if task.id == doing.first?.id, model.held(task), let block = model.saved.running(at: model.now) { DoingCard(task: task, block: block) } else { TaskRow(task: task, bucket: .doing) }
                    }
                }
                if !next.isEmpty { heading("Siguiente", first: front.isEmpty && doing.isEmpty, .next); ForEach(next) { TaskRow(task: $0, bucket: .next) } }
                if !after.isEmpty {
                    LaterFold(count: after.reduce(0) { $0 + $1.tasks.count }, open: $unfolded)
                    if unfolded { ForEach(after) { group in
                        HStack(alignment: .firstTextBaseline) {
                            Text(group.plan?.title ?? group.bucket.name).font(group.plan == nil ? .subheadline.weight(.medium) : .headline).foregroundStyle(group.plan == nil ? Color.second : .ink)
                            if let plan = group.plan { Spacer(minLength: 8); Text(PlanDays.text(plan, model)).font(.subheadline).foregroundStyle(Color.second) }
                        }.padding(.top, group.plan == nil ? 8 : 12).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader).accessibilityIdentifier("grupo-" + group.id)
                            .listRowInsets(.vertical, 0).listRowBackground(Color.black).listRowSeparator(.hidden)
                        ForEach(group.tasks) { TaskRow(task: $0, bucket: group.bucket) }
                    } }
                }
                if !later.isEmpty { heading("Que no se te olvide", first: tasks.isEmpty && front.isEmpty, .second); ForEach(later) { if case let .date(r, day) = $0 { reminder(r, day) } } }
                if !offered.isEmpty { FreeOffer(list: offered) }
                if model.offersPeople, !tasks.isEmpty || !front.isEmpty || !later.isEmpty { PeopleOffer() }
            }
            .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).scrollContentBackground(.hidden).background(.black).modifier(FadesUnderBar())
            .overlay { if tasks.isEmpty && front.isEmpty && later.isEmpty && offered.isEmpty {
                if model.agenda.alone == true { ContentUnavailableView("Aún no ha llegado nada del Mac", systemImage: "icloud", description: Text("Abre Deep Work en el Mac para ver aquí tus tareas.")) }
                else { ContentUnavailableView("Nada pendiente", systemImage: "checkmark.circle", description: Text("Lo que apuntes con + sale aquí.")) }
            } }
            .navigationTitle("Tareas").toolbarTitleDisplayMode(.inlineLarge)
            .toolbar { if model.agenda.free != nil { ToolbarItem(placement: .topBarTrailing) { FreeSwitch() } } }
            }
        }
    }

    /// A row, not the list's own header: that one stays at the top as it scrolls and was drawn over the clock.
    private func heading(_ name: String, first: Bool = false, _ color: Color) -> some View {
        Text(name).font(.title3.weight(.bold)).foregroundStyle(color).padding(.top, first ? 8 : 20).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
            .listRowInsets(.vertical, 0).listRowBackground(Color.black).listRowSeparator(.hidden)
    }
    private func reminder(_ r: Reminder, _ day: Day) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            // As wide as the circle of a task: one column of icons and one of words.
            Check(on: false).font(.body).imageScale(.large).hidden().overlay { Image(systemName: r.yearly ? "gift" : "bell").foregroundStyle(.secondary) }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) { Text(r.title); ReminderWhen(reminder: r, day: day) }
        }
            .listRowBackground(Color.black).listRowSeparator(.hidden).accessibilityElement(children: .combine).accessibilityIdentifier("recordatorio-\(r.id)")
            .swipeActions { if !r.isEvent { Button(r.yearly ? "Quitar" : "Hecho", systemImage: r.yearly ? "trash" : "checkmark", role: r.yearly ? .destructive : nil) { model.remove(r) }.tint(r.yearly ? .red : .green) } }
    }
}

/// «Más tarde 4 ›»: what is not for now, folded until asked for.
private struct LaterFold: View {
    var count: Int
    @Binding var open: Bool
    var body: some View {
        Button { withAnimation(Move.smooth) { open.toggle() } } label: {
            HStack(spacing: 10) {
                Text("Más tarde").font(.title3.weight(.bold)).foregroundStyle(Color.later); Spacer(minLength: 0)
                Text("\(count)").monospacedDigit().foregroundStyle(Color.second)
                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Color.second).rotationEffect(.degrees(open ? 90 : 0))
            }.padding(.top, 20).padding(.bottom, 6).frame(minHeight: 44).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityLabel("Más tarde, \(count)").accessibilityValue(open ? "desplegado" : "plegado").accessibilityIdentifier("mas-tarde")
            .listRowInsets(.vertical, 0).listRowBackground(Color.black).listRowSeparator(.hidden)
    }
}
/// The task under way: the one thing of the list with a colour behind, what is left of its block and its pause.
private struct DoingCard: View {
    @Environment(DayModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    var task: TaskEntry, block: Block
    var body: some View {
        let paused = block.openPause != nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 11) {
                Button { model.finish(task) } label: { Check(on: model.leaving.contains(task.id), ring: .black, fill: .black).font(.body).imageScale(.large).contentShape(.rect.inset(by: -11)) }.buttonStyle(.borderless)
                    .accessibilityLabel("Completar \(task.title)").accessibilityIdentifier("completar-\(task.id)")
                Button { model.openTask(task.id) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.title).fontWeight(.semibold).multilineTextAlignment(.leading)
                        HStack(spacing: 6) { if let p = task.priority { Text("P\(p)").fontWeight(.bold) }; Text(task.project).lineLimit(1) }.font(.subheadline)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityLabel("En curso, " + task.title).accessibilityHint("Abre para cambiarla").accessibilityIdentifier("tarea-\(task.id)")
            }
            let line = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            line {
                Group {
                    if paused { Text(BlockView.clock(block.remaining(at: model.now))) }
                    else { Text(timerInterval: Place.real(min(model.now, block.end))...Place.real(block.end), countsDown: true) }
                }.font(.system(size: 44, weight: .bold).monospacedDigit()).tracking(-1.4).lineLimit(1).minimumScaleFactor(0.6).accessibilityLabel(paused ? "En pausa" : "Queda").frame(maxWidth: .infinity, alignment: .leading)
                Button { model.togglePause() } label: { Text(paused ? "Seguir" : "Pausar").font(.headline).foregroundStyle(.white).padding(.horizontal, 20).frame(minHeight: 44).background(.black, in: .capsule) }
                    .buttonStyle(.plain).accessibilityIdentifier("tareas-pausar")
            }
        }
        .foregroundStyle(.black).padding(.horizontal, 14).padding(.vertical, 13)
        .background(Color.doing, in: .rect(cornerRadius: 22, style: .continuous))
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 8, trailing: 12)).listRowBackground(Color.black).listRowSeparator(.hidden)
    }
}
/// «¿Para cuándo?»: where a task goes when it is not for now. One touch.
struct LaterSheet: View {
    @Environment(DayModel.self) private var model
    var task: TaskEntry
    @State private var tall: CGFloat = 380
    @State private var picking = false
    var body: some View {
        // Its origin would refuse another day for one that repeats.
        let dated = task.repeats != true, monday = model.today.adding(8 - model.today.weekday(model.calendar), model.calendar), friday = model.today.adding((5 - model.today.weekday(model.calendar) + 7) % 7, model.calendar)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) { Text(task.title).font(.title2.weight(.semibold)); Text("¿Para cuándo?").foregroundStyle(Color.second) }.padding(.horizontal, 8).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    // What it is for, before when: with that it has its time.
                    ForEach(model.plans.prefix(4)) { plan in if plan.tasks?.contains(task.id) != true { choice("Para " + plan.title, PlanDays.text(plan, model), "plan-" + plan.id) { model.put(task, in: plan) } } }
                    if dated {
                        choice("Mañana", day(model.today.adding(1, model.calendar)), "manana") { model.postpone(task, to: model.today.adding(1, model.calendar)) }
                        if friday > model.today.adding(1, model.calendar) { choice("Viernes", day(friday), "viernes") { model.postpone(task, to: friday) } }
                        if monday > model.today.adding(1, model.calendar) { choice("Lunes", day(monday), "lunes") { model.postpone(task, to: monday) } }
                        choice("Elegir día…", "", "elegir-dia") { withAnimation(Move.smooth) { picking.toggle() } }
                        if picking {
                            DatePicker("Día", selection: Binding { (task.due.map { max($0, model.today.adding(1, model.calendar)) } ?? model.today.adding(1, model.calendar)).start(model.calendar) } set: { model.postpone(task, to: Day($0, model.calendar)) },
                                       in: model.today.adding(1, model.calendar).start(model.calendar)..., displayedComponents: .date).datePickerStyle(.graphical).tint(Color.later).transition(.opacity)
                        }
                    }
                    choice("Sin fecha", "", "algun-dia") { model.place(task, .someday) }
                }
            }.padding(.horizontal, 14).padding(.top, 26).padding(.bottom, 8).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden).presentationDetents([.height(tall)]).presentationDragIndicator(.visible).presentationBackground(Color.surface)
    }
    private func day(_ day: Day) -> String { day.start(model.calendar).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: "es_ES"))) }
    private func choice(_ name: String, _ detail: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 13) { Circle().fill(Color.later).frame(width: 11, height: 11); Text(name).fontWeight(.medium); Spacer(minLength: 8); Text(detail).foregroundStyle(Color.second) }.padding(.horizontal, 8).frame(minHeight: 50).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityIdentifier("para-" + id)
    }
}
extension TaskBucket {
    var name: String { switch self { case .next: "Siguiente"; case .doing: "En curso"; case .dated: "Con fecha"; case .waiting, .someday: "Sin fecha" } }
    var color: Color { switch self { case .next: .next; case .doing: .doing; case .waiting, .dated, .someday: .later } }
}

/// «hoy», «jueves 7», «lun 4 a mié 6», «5 jun».
@MainActor enum PlanDays {
    static func text(_ plan: Reminder, _ model: DayModel) -> String {
        let left = plan.day.days(since: model.today, model.calendar), far = left > 20
        func short(_ day: Day) -> String { far ? "\(day.day) \(Spanish.shortMonth(day))" : "\(Spanish.weekday(day, model.calendar).prefix(3)) \(day.day)" }
        if plan.last > plan.day { return short(plan.day) + " a " + short(plan.last) }
        return left == 0 ? "hoy" : left == 1 ? "mañana" : far ? short(plan.day) : "\(Spanish.weekday(plan.day, model.calendar)) \(plan.day.day)"
    }
}

/// At the end of the list, once: with either answer it goes for good.
private struct PeopleOffer: View {
    @Environment(DayModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("¿Te aviso de los cumpleaños de tus contactos?").accessibilityIdentifier("contactos-pregunta")
                Text("Se leen en este iPhone. Solo sale un nombre si apuntas su regalo.").font(.subheadline).foregroundStyle(Color.second)
            }.accessibilityElement(children: .combine)
            HStack(spacing: 20) {
                Button("Avisarme") { withAnimation(Move.smooth) { model.answerPeople(true) } }.small().tint(.orange).accessibilityIdentifier("contactos-si")
                Button("No, nunca") { withAnimation(Move.smooth) { model.answerPeople(false) } }.small().tint(.secondary).accessibilityIdentifier("contactos-no")
            }
        }
        .padding(.top, 24).padding(.bottom, 12).listRowBackground(Color.black).listRowSeparator(.hidden)
    }
}

/// Once a day, what was written with something that could mean two things. One question at a time and one touch; not answered, it stays as it was written.
private struct ClearUp: View {
    @Environment(DayModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    var list: [(unclear: Unclear, task: TaskEntry, question: Question)]
    @State private var total = 0
    var body: some View {
        if let one = list.first {
            VStack(alignment: .leading, spacing: 4) {
                Text(words(one.task.title, one.question.words)).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                HStack(alignment: .firstTextBaseline) {
                    Text(one.question.why); Spacer(minLength: 8)
                    if total > 1 { Text("\(total - list.count + 1) de \(total)").monospacedDigit() }
                }.font(.callout).foregroundStyle(Color.second)
                let line = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 9)) : AnyLayout(HStackLayout(spacing: 9))
                line {
                    ForEach(Array(one.question.meanings.enumerated()), id: \.element.id) { n, meaning in
                        answer(meaning.label, meaning.detail, first: n == 0) { model.clear(one.unclear, as: meaning) }.accessibilityIdentifier("aclarar-\(n + 1)")
                    }
                    let dated = one.question.meanings.contains { $0.due != nil && one.task.due == nil }
                    answer(dated ? "Sin fecha" : "No", dated ? "a la lista" : "sin proyecto", first: false) { model.clear(one.unclear, as: nil) }.accessibilityIdentifier("aclarar-no")
                }.padding(.top, 11)
            }
            .padding(.bottom, 14).id(one.unclear.id).transition(.asymmetric(insertion: .opacity, removal: .identity))
            .contextMenu { Button("Preguntar mañana", systemImage: "moon") { model.clearLater() } }
            .accessibilityElement(children: .contain).accessibilityAction(named: "Preguntar mañana") { model.clearLater() }
            .onAppear { total = max(total, list.count) }.onChange(of: list.count) { total = max(total, list.count) }
            .listRowInsets(.init(top: 8, leading: 20, bottom: 0, trailing: 20)).listRowBackground(Color.black).listRowSeparator(.hidden)
        }
    }
    private func words(_ title: String, _ unclear: String) -> AttributedString {
        var all = AttributedString(title); if let place = all.range(of: unclear, options: .caseInsensitive) { all[place].foregroundColor = .amber }; return all
    }
    private func answer(_ label: String, _ detail: String, first: Bool, _ choose: @escaping () -> Void) -> some View {
        Button { withAnimation(Move.smooth) { choose() } } label: {
            VStack(spacing: 1) { Text(label).font(.headline).lineLimit(2).minimumScaleFactor(0.7); Text(detail).font(.subheadline).foregroundStyle(first ? Color(hex: 0x4C4C50) : .second) }
                .multilineTextAlignment(.center).foregroundStyle(first ? .black : Color.ink).padding(.vertical, 12).padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 60).background(first ? Color.ink : .surface, in: .rect(cornerRadius: 18, style: .continuous)).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
    }
}
/// When a date is, and its hour: red if it went by, orange if it is near.
private struct ReminderWhen: View {
    @Environment(DayModel.self) private var model
    var reminder: Reminder, day: Day
    @MainActor static func said(_ reminder: Reminder, _ day: Day, _ model: DayModel) -> String {
        let left = day.days(since: model.today, model.calendar), hour = reminder.minutes.map { ", " + Spanish.clock(minutes: $0) } ?? ""
        return (left < 0 ? Spanish.due(day, today: model.today, model.calendar) : left <= 3 ? Spanish.inDays(left) : Spanish.when(day, today: model.today, model.calendar)) + hour
    }
    var body: some View {
        let left = day.days(since: model.today, model.calendar)
        Text(Self.said(reminder, day, model)).font(.subheadline).foregroundStyle(left < 0 ? .red : left <= 3 ? .orange : .secondary)
    }
}
/// Under the bar of tabs nothing is read, as in the day: through its glass the words were seen bent.
struct FadesUnderBar: ViewModifier {
    @State private var foot: CGFloat = 0
    func body(content: Content) -> some View {
        content.contentMargins(.bottom, 18, for: .scrollContent).onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { foot = $0 }
            .overlay(alignment: .bottom) {
                VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 36); Color.black.frame(height: max(0, foot - 18)) }
                    .ignoresSafeArea(.container, edges: .bottom).allowsHitTesting(false).accessibilityHidden(true)
            }
    }
}
/// Something that is today, or that can be dealt with now, in one line: what it is, and at its end when, or its button.
private struct FrontCell: View {
    @Environment(DayModel.self) private var model
    var row: FrontRow
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Check(on: false).font(.body).imageScale(.large).hidden().overlay { Image(systemName: symbol).foregroundStyle(.orange) }.accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) { said.lineLimit(1).fixedSize(); Spacer(minLength: 6); HStack(spacing: 8) { offer }.lineLimit(1).fixedSize() }
                // A long name, or large text: what does not fit goes under it.
                VStack(alignment: .leading, spacing: 6) { said; ViewThatFits(in: .horizontal) { HStack(spacing: 10) { offer }.lineLimit(1).fixedSize(); VStack(alignment: .leading, spacing: 6) { offer } } }.frame(maxWidth: .infinity, alignment: .leading)
            }.font(.callout).frame(minHeight: 32)
        }
        .swipeActions {
            switch row {
            case let .date(r, _): if !r.isEvent { Button(r.yearly ? "Quitar" : "Hecho", systemImage: r.yearly ? "trash" : "checkmark", role: r.yearly ? .destructive : nil) { model.remove(r) }.tint(r.yearly ? .red : .green) }
            case let .asks(one): Button("Ya está", systemImage: "checkmark") { model.answer(one, .done) }.tint(.green)
            }
        }
    }
    @ViewBuilder private var said: some View {
        switch row {
        case let .date(r, day): Text(r.title).accessibilityLabel(r.title + ", " + ReminderWhen.said(r, day, model)).accessibilityIdentifier("recordatorio-\(r.id)")
        case let .asks(one): Text(one.title).accessibilityLabel(one.title + ". " + one.detail).accessibilityIdentifier("pide-\(one.id)")
        }
    }
    @ViewBuilder private var offer: some View {
        switch row {
        case let .date(r, day):
            // Today, its hour is enough; VoiceOver says both.
            Group { if day == model.today, let minutes = r.minutes { Text(Spanish.clock(minutes: minutes)).font(.subheadline).foregroundStyle(.orange) } else { ReminderWhen(reminder: r, day: day) } }.accessibilityHidden(true)
            if !r.yearly, !r.isEvent { button("Hecho") { model.remove(r) }.accessibilityLabel("Hecho, \(r.title)") }
        case let .asks(one): button(one.button) { model.answer(one, .write) }.accessibilityIdentifier("apuntar-\(one.id)")
        }
    }
    private var symbol: String {
        switch row {
        case let .date(r, _): r.yearly ? "gift" : "bell"
        case let .asks(one):
            switch one.kind {
            case .birthday, .anniversary, .christmas, .kings, .father, .mother: "gift"
            case .valentine: "heart"
            case .trip: "suitcase"
            case .exam: "graduationcap"
            case .papers: "person.text.rectangle"
            case .inspection, .insurance: "checkmark.shield"
            case .renewal, .expiry: "calendar.badge.exclamationmark"
            }
        }
    }
    private func button(_ title: String, _ action: @escaping () -> Void) -> some View { Button(title, action: action).small().tint(.orange) }
}
private extension Button {
    /// The ones that go in a line of the list.
    func small() -> some View { font(.footnote.weight(.semibold)).multilineTextAlignment(.leading).buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.mini).contentShape(.rect.inset(by: -9)) }
}

/// A task to do, the same in the list and where it is searched: words on the ground, its circle in the colour of where it stands.
struct TaskRow: View {
    @Environment(DayModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    var task: TaskEntry
    /// Where it stands; nil where it is searched: it is worked out.
    var bucket: TaskBucket?
    /// What the screen has to let go of before its sheet opens over it.
    var before: () -> Void = {}
    private var gone: Bool { model.leaving.contains(task.id) }

    var body: some View {
        let bucket = bucket ?? model.bucket(task), held = model.held(task)
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { model.finish(task) } label: { Check(on: gone, ring: bucket.color).font(.body).imageScale(.large).contentShape(.rect.inset(by: -11)) }.buttonStyle(.borderless)
                .accessibilityLabel("Completar \(task.title)").accessibilityIdentifier("completar-\(task.id)")
            VStack(alignment: .leading, spacing: 2) {
                Button { before(); model.openTask(task.id) } label: {
                    Text(task.title).fontWeight(.medium).foregroundStyle(Color.ink).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityLabel(spoken(bucket)).accessibilityHint("Abre para cambiarla").accessibilityIdentifier("tarea-\(task.id)")
                if type > .xLarge { VStack(alignment: .leading, spacing: 2) { footer; when(bucket) } } else { HStack(spacing: 8) { footer; Spacer(minLength: 0); when(bucket) } }
            }
        }
        .padding(.vertical, 9)
        .opacity(gone ? 0.4 : 1).animation(.default, value: gone)
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)).listRowBackground(Color.black).listRowSeparator(.hidden)
        // In the block under way it is being done until it stops.
        .swipeActions(edge: .leading) { if !held {
            if bucket == .doing { Button("Siguiente", systemImage: "arrow.uturn.backward") { model.place(task, .next) }.tint(Color.next) }
            else { Button("En curso", systemImage: "play.fill") { model.place(task, .doing) }.tint(Color.doing) }
        } }
        .swipeActions(edge: .trailing) { if !held { Button("Más tarde", systemImage: "clock") { model.askLater(task) }.tint(Color.later) } }
        .contextMenu {
            if !held { Section {
                if bucket != .doing { Button("En curso", systemImage: "play.fill") { model.place(task, .doing) } }
                if bucket != .next { Button("Siguiente", systemImage: "arrow.right") { model.place(task, .next) } }
                Button("Más tarde…", systemImage: "clock") { model.askLater(task) }
            } }
            if model.canAddToRunning(task) {
                Button("Añadir al bloque en curso…", systemImage: "plus") { model.addToRunning(task) }
            }
            Button("Preparar bloque…", systemImage: "calendar.badge.plus") { model.openPlan(for: task) }
            Picker("Prioridad", systemImage: "exclamationmark", selection: Binding { task.priority ?? 4 } set: { model.setPriority(task, $0 == 4 ? nil : $0) }) { PriorityNames() }.pickerStyle(.menu)
            Button("Borrar", systemImage: "trash", role: .destructive) { model.remove(task) }
        }
    }

    static func symbol(_ project: String) -> String {
        let name = project.lowercased()
        if name.contains("universidad") || name.contains("estudio") { return "graduationcap" }
        if name.contains("personal") { return "person" }
        if name.contains("servidor") { return "server.rack" }
        if name.contains("casa") { return "house" }
        if name.contains("tienda") || name.contains("negocio") { return "bag" }
        if name.contains("deep work") { return "laptopcomputer" }
        return "folder"
    }
    /// «P1 Estudio · 50 min».
    private var footer: some View {
        HStack(spacing: 6) {
            if let p = task.priority { Text("P\(p)").fontWeight(p == 3 ? .medium : .bold).foregroundStyle(p == 1 ? Color.ink : .second) }
            let words = [task.project, task.worked.map { Spanish.duration(TimeInterval($0 * 60)) } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            if !words.isEmpty { Text(words).foregroundStyle(Color.second).lineLimit(1) }
            if task.repeats == true { Image(systemName: "repeat").font(.caption).foregroundStyle(Color.second).accessibilityHidden(true) }
            if let link = task.link, let name = task.linkName {
                Link(destination: link) { Image(systemName: "link").fontWeight(.medium) }.buttonStyle(.borderless).foregroundStyle(.secondary)
                    .accessibilityLabel("Abrir \(name), \(task.title)").accessibilityIdentifier("abrir-\(task.id)")
            }
        }.font(.subheadline)
    }
    /// A day still ahead of what can be done now is when it is due. One that is for someday has none to say.
    private func said(_ bucket: TaskBucket) -> String? {
        guard let due = task.due, bucket != .someday else { return nil }
        let day = Spanish.due(due, today: model.today, model.calendar)
        return due > model.today && [.next, .doing].contains(bucket) ? "vence " + day : day
    }
    @ViewBuilder private func when(_ bucket: TaskBucket) -> some View {
        if let text = said(bucket), let due = task.due {
            Text(text).foregroundStyle(due < model.today ? .red : due == model.today ? .orange : Color.second).font(.subheadline).fixedSize().accessibilityHidden(true)
        }
    }
    private func spoken(_ bucket: TaskBucket) -> String {
        [task.title, task.priority.map { "prioridad " + ["alta", "media", "baja"][max(0, min(2, $0 - 1))] } ?? "", task.project, bucket.name.lowercased(), said(bucket) ?? "", task.repeats == true ? "se repite" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// «Personal · del viernes»: red if it is late.
struct DueLine: View {
    @Environment(DayModel.self) private var model
    var task: TaskEntry
    /// Listed under «Hoy», which already says it.
    var underToday = false
    var body: some View {
        let due = underToday ? nil : task.due.map { DueText.text($0, model) }
        let project = Text(task.project)
        Group {
            // How often is in its origin; here, that it comes back.
            let back = task.repeats == true ? Text(" \(Image(systemName: "repeat"))") : Text(verbatim: "")
            if let due { if task.project.isEmpty { Text("\(due)\(back)") } else { Text("\(project) · \(due)\(back)") } } else if !task.project.isEmpty { Text("\(project)\(back)") } else if task.repeats == true { back }
        }.font(.subheadline).foregroundStyle(.secondary)
    }
}
/// «del viernes», red if it is late.
struct DueText: View {
    @Environment(DayModel.self) private var model
    var due: Day
    var body: some View { Self.text(due, model) }
    @MainActor static func text(_ due: Day, _ model: DayModel) -> Text {
        let left = due.days(since: model.today, model.calendar)
        return Text(Spanish.due(due, today: model.today, model.calendar)).foregroundStyle(left < 0 ? .red : left == 0 ? .orange : .secondary)
    }
}
struct DueButtons: View {
    @Environment(DayModel.self) private var model
    var task: TaskEntry
    var body: some View {
        Button("Hoy", systemImage: "calendar") { model.setDue(task, model.today) }
        Button("Mañana", systemImage: "sunrise") { model.setDue(task, model.today.adding(1, model.calendar)) }
        if task.due != nil { Button("Sin fecha", systemImage: "calendar.badge.minus") { model.setDue(task, nil) } }
    }
}
struct PriorityNames: View {
    var body: some View { Text("Ninguna").tag(4); Text("Baja").tag(3); Text("Media").tag(2); Text("Alta").tag(1) }
}

import PhoneCore
import SwiftUI

/// What there is to do, like a list of Reminders. The circle completes, a swipe gives it an hour or deletes it, a tap opens it.
struct TasksScreen: View {
    @Environment(DayModel.self) private var model

    var body: some View {
        // What his life asks for goes before what he has to do.
        let all = model.agenda.front(now: model.now, model.calendar), front = all.rows, later = all.later
        let tasks = model.listed.filter { !all.tasks.contains($0.id) }
        // As on the Mac: by priority («P1»…«P3», then «Sin prioridad»); within each, by day.
        let groups = [(1, "P1"), (2, "P2"), (3, "P3"), (4, "Sin prioridad")].map { level, name in (level, name, tasks.filter { ($0.priority ?? 4) == level }) }.filter { !$0.2.isEmpty }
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
                ForEach(groups, id: \.0) { level, name, tasks in
                    if groups.count > 1 || !front.isEmpty || level != 4 { heading(name, first: level == groups[0].0 && front.isEmpty, quiet: level == 4) }
                    ForEach(tasks) { TaskRow(task: $0) }
                }
                if !later.isEmpty { heading("Más adelante", first: tasks.isEmpty && front.isEmpty, quiet: true); ForEach(later) { if case let .date(r, day) = $0 { reminder(r, day) } } }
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
    private func heading(_ name: String, first: Bool = false, quiet: Bool = false) -> some View {
        Text(name).font(.title3.weight(.bold)).foregroundStyle(quiet ? Color.second : .ink).padding(.top, first ? 8 : 20).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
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

/// A task to do, the same in the list and where it is searched: rounded card with title on top and project + date + origin badge below.
struct TaskRow: View {
    @Environment(DayModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    var task: TaskEntry
    /// What the screen has to let go of before its sheet opens over it.
    var before: () -> Void = {}
    private var first: Bool { task.priority == 1 }
    private var gone: Bool { model.leaving.contains(task.id) }
    private var large: Bool { type > .xLarge }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 11) {
                Button { model.finish(task) } label: { Check(on: gone, ring: first ? .orange : .quiet.opacity(0.7)).font(.body).imageScale(.large).contentShape(.rect.inset(by: -11)) }.buttonStyle(.borderless)
                    .accessibilityLabel("Completar \(task.title)").accessibilityIdentifier("completar-\(task.id)")
                Button { before(); model.openTask(task.id) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if let p = task.priority { Text(String(repeating: "!", count: max(1, 4 - p))).foregroundStyle(.orange) }
                        Text(task.title).fontWeight(first ? .semibold : .medium).foregroundStyle(task.due == nil && !first ? Color.ink.opacity(0.84) : .ink).multilineTextAlignment(.leading)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain).accessibilityLabel(spoken).accessibilityHint("Abre para cambiarla").accessibilityIdentifier("tarea-\(task.id)")
            }
            if large {
                VStack(alignment: .leading, spacing: 4) {
                    footerLeft
                    HStack(spacing: 6) { footerRight; Spacer(minLength: 0) }
                }.padding(.leading, 30)
            } else {
                HStack(alignment: .center, spacing: 11) {
                    projectIcon.frame(width: 22, alignment: .center).accessibilityHidden(true)
                    footerLeft
                    Spacer(minLength: 8)
                    footerRight
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.surface)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 0.5)))
        .opacity(gone ? 0.4 : 1).animation(.default, value: gone)
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)).listRowBackground(Color.black).listRowSeparator(.hidden)
        .swipeActions(edge: .leading) { Button("Bloque", systemImage: "calendar.badge.plus") { model.openPlan(for: task) }.tint(.orange) }
        .swipeActions(edge: .trailing) {
            Button("Borrar", systemImage: "trash", role: .destructive) { model.remove(task) }.tint(.red)
            // Todoist refuses another day for one that repeats: it would go and come back.
            if task.repeats != true { Button("Mañana", systemImage: "sunrise") { model.setDue(task, model.today.adding(1, model.calendar)) }.tint(.indigo) }
        }
        .contextMenu {
            if model.canAddToRunning(task) {
                Button("Añadir al bloque en curso…", systemImage: "plus") { model.addToRunning(task) }
            }
            Button("Preparar bloque…", systemImage: "calendar.badge.plus") { model.openPlan(for: task) }
            if task.repeats != true { Section { DueButtons(task: task) } }
            Picker("Prioridad", systemImage: "exclamationmark", selection: Binding { task.priority ?? 4 } set: { model.setPriority(task, $0 == 4 ? nil : $0) }) { PriorityNames() }.pickerStyle(.menu)
            Button("Borrar", systemImage: "trash", role: .destructive) { model.remove(task) }
        }
    }

    private var projectSymbol: String { Self.symbol(task.project) }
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
    @ViewBuilder private var projectIcon: some View {
        if !task.project.isEmpty {
            Image(systemName: projectSymbol).font(.caption).foregroundStyle(Color.second)
        }
    }
    private var footerLeft: some View {
        HStack(spacing: 6) {
            if !task.project.isEmpty {
                Text(task.project).font(.subheadline).foregroundStyle(Color.second).lineLimit(1)
            }
            if task.repeats == true {
                Image(systemName: "repeat").font(.caption).foregroundStyle(Color.second).accessibilityHidden(true)
            }
            if let link = task.link, let name = task.linkName {
                Link(destination: link) { Image(systemName: "link").font(.subheadline.weight(.medium)) }.buttonStyle(.borderless).foregroundStyle(.secondary)
                    .accessibilityLabel("Abrir \(name), \(task.title)").accessibilityIdentifier("abrir-\(task.id)")
            }
        }
    }
    private var footerRight: some View {
        HStack(spacing: 7) {
            if let due = task.due { DueText(due: due).font(.subheadline).fixedSize().accessibilityHidden(true) }
            OriginBadge(origin: task.origin).accessibilityHidden(true)
        }
    }
    private var spoken: String {
        let originName = switch task.origin { case "todoist": "Todoist"; case "notion": "Notion"; case "reminders": "Recordatorios"; default: "" }
        return [task.title, task.priority.map { "prioridad " + ["alta", "media", "baja"][max(0, min(2, $0 - 1))] } ?? "", task.project, originName, task.due.map { Spanish.due($0, today: model.today, model.calendar) } ?? "", task.repeats == true ? "se repite" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Small vector badge for Todoist, Notion, Reminders or Deep Work (fallback when origin is not known yet).
private struct OriginBadge: View {
    var origin: String?
    var body: some View {
        ZStack {
            switch origin {
            case "todoist":
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Color(red: 0.90, green: 0.40, blue: 0.36))
                Path { p in
                    for row in 0..<3 {
                        let dy = CGFloat(row) * 3.4
                        p.move(to: CGPoint(x: 2.6, y: 4.5 + dy))
                        p.addLine(to: CGPoint(x: 5.6, y: 6.4 + dy))
                        p.addLine(to: CGPoint(x: 12.6, y: 2.7 + dy))
                    }
                }.stroke(Color.white, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
            case "notion":
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Color.white.opacity(0.10))
                    .overlay(RoundedRectangle(cornerRadius: 3.5, style: .continuous).stroke(Color.white.opacity(0.45), lineWidth: 1))
                Text("N").font(.system(size: 10, weight: .bold, design: .serif)).foregroundStyle(Color.ink)
            case "reminders":
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Color.orange)
                VStack(spacing: 2.1) {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: 1.8) {
                            Circle().fill(Color.white).frame(width: 2, height: 2)
                            RoundedRectangle(cornerRadius: 0.6).fill(Color.white).frame(width: 6.5, height: 1.3)
                        }
                    }
                }
            default:
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Color.white.opacity(0.12))
                Circle().fill(Color(red: 0.78, green: 0.95, blue: 0.35)).frame(width: 6, height: 6)
            }
        }.frame(width: 16, height: 16)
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

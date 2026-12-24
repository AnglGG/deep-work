import PhoneCore
import SwiftUI

/// What there is to do, like a list of Reminders. The circle completes, a swipe gives it an hour or deletes it, a tap opens it.
struct TasksScreen: View {
    @Environment(DayModel.self) private var model

    var body: some View {
        let tasks = model.listed, dated = tasks.filter { $0.due != nil }, rest = tasks.filter { $0.due == nil }
        // As on the Mac: what is late, today's and what comes, named only when there is more than one.
        let groups = [("Atrasado", dated.filter { $0.due! < model.today }), ("Hoy", dated.filter { $0.due! == model.today }), ("Próximos días", dated.filter { $0.due! > model.today })].filter { !$0.1.isEmpty }
        let soon = model.agenda.upcoming(from: model.today, model.calendar)
        let unclear = model.unclear
        NavigationStack {
            List {
                if !unclear.isEmpty { ClearUp(list: unclear) }
                ForEach(groups, id: \.0) { name, tasks in
                    if groups.count > 1 { heading(name, first: name == groups[0].0) }
                    ForEach(tasks) { TaskRow(task: $0, underToday: groups.count > 1 && name == "Hoy") }
                }
                if !rest.isEmpty { if !dated.isEmpty { heading("Sin fecha") }; ForEach(rest) { TaskRow(task: $0) } }
                if !soon.isEmpty { heading("Que no se te olvide", first: tasks.isEmpty); ForEach(soon, id: \.reminder.id) { reminder($0.reminder, $0.day) } }
            }
            .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).scrollContentBackground(.hidden).background(.black)
            .overlay { if tasks.isEmpty && soon.isEmpty {
                if model.agenda.alone == true { ContentUnavailableView("Aún no ha llegado nada del Mac", systemImage: "icloud", description: Text("Abre Deep Work en el Mac para ver aquí tus tareas.")) }
                else { ContentUnavailableView("Nada pendiente", systemImage: "checkmark.circle", description: Text("Lo que apuntes con + sale aquí.")) }
            } }
            .navigationTitle("Tareas").toolbarTitleDisplayMode(.inlineLarge)
        }
    }

    /// A row, not the list's own header: that one stays at the top as it scrolls and was drawn over the clock.
    private func heading(_ name: String, first: Bool = false) -> some View {
        Text(name).font(.headline).foregroundStyle(.secondary).padding(.top, first ? 8 : 14).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
            .listRowInsets(.vertical, 0).listRowBackground(Color.black).listRowSeparator(.hidden)
    }
    private func reminder(_ r: Reminder, _ day: Day) -> some View {
        let left = day.days(since: model.today, model.calendar), hour = r.minutes.map { ", " + Spanish.clock(minutes: $0) } ?? ""
        let when = left < 0 ? Spanish.due(day, today: model.today, model.calendar) : left <= 3 ? Spanish.inDays(left) : Spanish.when(day, today: model.today, model.calendar)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            // As wide as the circle of a task: one column of icons and one of words.
            Check(on: false).font(.body).imageScale(.large).hidden().overlay { Image(systemName: r.yearly ? "gift" : "bell").foregroundStyle(.secondary) }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) { Text(r.title); Text(when + hour).font(.subheadline).foregroundStyle(left < 0 ? .red : left <= 3 ? .orange : .secondary) }
        }
            .listRowBackground(Color.black).listRowSeparator(.hidden).accessibilityElement(children: .combine).accessibilityIdentifier("recordatorio-\(r.id)")
            .swipeActions { Button(r.yearly ? "Quitar" : "Hecho", systemImage: r.yearly ? "trash" : "checkmark", role: r.yearly ? .destructive : nil) { model.remove(r) }.tint(r.yearly ? .red : .green) }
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

/// A task to do, the same in the list and where it is searched.
struct TaskRow: View {
    @Environment(DayModel.self) private var model
    var task: TaskEntry
    /// Listed under «Hoy», which already says it.
    var underToday = false
    private var gone: Bool { model.leaving.contains(task.id) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { model.finish(task) } label: { Check(on: gone, ring: .quiet.opacity(0.7)).font(.body).imageScale(.large).contentShape(.rect.inset(by: -11)) }.buttonStyle(.borderless)
                .accessibilityLabel("Completar \(task.title)").accessibilityIdentifier("completar-\(task.id)")
            Button { model.openTask(task.id) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if let p = task.priority { Text(String(repeating: "!", count: max(1, 4 - p))).foregroundStyle(.orange) }
                        Text(task.title).multilineTextAlignment(.leading)
                    }
                    DueLine(task: task, underToday: underToday)
                }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 11).contentShape(.rect).padding(.vertical, -11) // A row of one line is touched across its whole height.
            }.buttonStyle(.plain).accessibilityLabel(spoken).accessibilityHint("Abre para cambiarla").accessibilityIdentifier("tarea-\(task.id)")
            if let link = task.link, let name = task.linkName {
                Link(destination: link) { Image(systemName: "safari").font(.title3) }.buttonStyle(.borderless).foregroundStyle(.secondary)
                    .accessibilityLabel("Abrir el enlace de \(task.title), \(name)").accessibilityIdentifier("abrir-\(task.id)")
            }
        }
        .frame(minHeight: 30).opacity(gone ? 0.4 : 1).animation(.default, value: gone).listRowInsets(.vertical, 7).listRowBackground(Color.black).listRowSeparator(.hidden)
        .swipeActions(edge: .leading) { Button("Poner hora", systemImage: "calendar.badge.clock") { model.place(task) }.tint(.orange) }
        .swipeActions(edge: .trailing) {
            Button("Borrar", systemImage: "trash", role: .destructive) { model.remove(task) }.tint(.red)
            Button("Mañana", systemImage: "sunrise") { model.setDue(task, model.today.adding(1, model.calendar)) }.tint(.indigo)
        }
        .contextMenu {
            Button("Poner hora…", systemImage: "calendar.badge.clock") { model.openPlan(for: task) }
            Section { DueButtons(task: task) }
            Picker("Prioridad", systemImage: "exclamationmark", selection: Binding { task.priority ?? 4 } set: { model.setPriority(task, $0 == 4 ? nil : $0) }) { PriorityNames() }.pickerStyle(.menu)
            Button("Borrar", systemImage: "trash", role: .destructive) { model.remove(task) }
        }
    }
    private var spoken: String {
        [task.title, task.priority.map { "prioridad " + ["alta", "media", "baja"][max(0, min(2, $0 - 1))] } ?? "", task.project, task.due.map { Spanish.due($0, today: model.today, model.calendar) } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// «Personal · del viernes»: red if it is late.
struct DueLine: View {
    @Environment(DayModel.self) private var model
    var task: TaskEntry
    /// Listed under «Hoy», which already says it.
    var underToday = false
    var body: some View {
        let left = task.due.map { $0.days(since: model.today, model.calendar) }
        let due = underToday ? nil : task.due.map { Text(Spanish.due($0, today: model.today, model.calendar)).foregroundStyle(left! < 0 ? .red : left == 0 ? .orange : .secondary) }
        let project = Text(task.project)
        Group {
            if let due { if task.project.isEmpty { due } else { Text("\(project) · \(due)") } } else if !task.project.isEmpty { project }
        }.font(.subheadline).foregroundStyle(.secondary)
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

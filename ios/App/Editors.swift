import PhoneCore
import SwiftUI

/// A task: everything about it is changed here, and kept as it changes.
struct TaskSheet: View {
    @Environment(DayModel.self) private var model
    var task: TaskEntry
    @State private var title = TitleEdit()
    @State private var selection: TextSelection?
    @FocusState private var naming: Bool
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Button { if task.done { model.step(task) } else { model.done(task) } } label: { Check(on: task.done).font(.body).imageScale(.large) }.buttonStyle(.borderless).accessibilityLabel(task.done ? "Desmarcar" : "Completar").accessibilityIdentifier("ficha-Hecha")
                        TextField("Título", text: $title.text, selection: $selection, axis: .vertical).font(.headline).focused($naming).submitLabel(.done).accessibilityIdentifier("tarea-titulo")
                        .onChange(of: title.text) { if title.text.contains("\n") { title.text = title.text.replacingOccurrences(of: "\n", with: ""); keep() } }
                    }
                    if let link = task.link, let name = task.linkName { Link(destination: link) { Label(name, systemImage: "safari") }.accessibilityIdentifier("ficha-abrir") }
                } footer: { if !task.project.isEmpty { Text(task.project) } }
                Section {
                    if task.repeats == true, let due = task.due {
                        LabeledContent { Text(Spanish.when(due, today: model.today, model.calendar)) } label: { Label("Se repite", systemImage: "repeat") }.accessibilityIdentifier("tarea-repite")
                    } else {
                    Toggle(isOn: Binding { task.due != nil } set: { model.setDue(task, $0 ? model.today : nil) }.animation()) {
                        Label { VStack(alignment: .leading) { Text("Fecha"); if let due = task.due { Text(Spanish.when(due, today: model.today, model.calendar)).font(.footnote).foregroundStyle(.tint).accessibilityIdentifier("tarea-fecha") } } } icon: { Image(systemName: "calendar") }
                    }.tint(.green).accessibilityIdentifier("con-fecha")
                    if let due = task.due {
                        DatePicker("Día", selection: Binding { due.start(model.calendar) } set: { model.setDue(task, Day($0, model.calendar)) }, displayedComponents: .date).datePickerStyle(.graphical).tint(.orange)
                    }
                    }
                    Picker(selection: Binding { task.priority ?? 4 } set: { model.setPriority(task, $0 == 4 ? nil : $0) }) { PriorityNames() } label: { Label("Prioridad", systemImage: "exclamationmark") }.accessibilityIdentifier("prioridad")
                }
                Section { Button("Poner hora", systemImage: "calendar.badge.clock") { model.openPlan(for: task) }.accessibilityIdentifier("ficha-Poner hora") }
                Section { Button("Borrar tarea", role: .destructive) { model.remove(task) }.tint(.red).accessibilityIdentifier("ficha-Borrar") }
            }
            .labelStyle(RowLabel()).navigationTitle("Tarea").toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo", systemImage: "checkmark") { model.close() }.accessibilityIdentifier("listo") }
            }
        }
        // It opens to go on writing; the next tap puts the cursor where it falls.
        .onChange(of: naming) { if naming { DispatchQueue.main.async { selection = TextSelection(insertionPoint: title.text.endIndex) } } }
        .onAppear { title = TitleEdit(task.title) }.onDisappear { keep() }
        // A change from the Mac does not step on what is being written; and what is written is kept if the app is left.
        .onChange(of: task.title) { title.arrived(task.title) }
        .onChange(of: phase) { if phase != .active { keep() } }
    }
    /// Only what he wrote: untouched, the name it has now on the Mac stays.
    private func keep() { if let written = title.change { model.rename(task, written); title.saved(as: model.saved.task(task.id)?.title) } }
}

/// «¿Qué haces a las 13:00?»: a block, new or not, with as many tasks as it takes. The day behind shows where it falls.
struct BlockSheet: View {
    @Environment(DayModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    @State private var fresh = ""
    @State private var leaving = false
    @FocusState private var writing: Bool

    var body: some View {
        if let plan = model.plan {
            let block = plan.id.flatMap { model.saved.block($0) }, phase = block?.phase(at: model.now), measured = block?.work != nil
            NavigationStack {
                List {
                    if let problem = model.planProblem { Section { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityIdentifier("plan-problema") } }
                    if !measured {
                        Section {
                            // Read from the model, never from the plan this was drawn with: typing fast, letters were lost.
                            TextField(model.saved.name(for: model.saved.tasks(of: plan)), text: Binding { model.plan?.title ?? "" } set: { model.plan?.title = $0 }).accessibilityIdentifier("plan-nombre").accessibilityLabel("Nombre")
                            // With very large text the length did not fit beside the hour.
                            let line = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout()), day = Day(plan.start, model.calendar)
                            line {
                                DatePicker("Empieza", selection: Binding { model.plan?.start ?? plan.start } set: { model.replan($0) }, in: day.start(model.calendar)...day.end(model.calendar).addingTimeInterval(-900), displayedComponents: .hourAndMinute).labelsHidden().fixedSize().accessibilityIdentifier("plan-empieza")
                                Stepper(value: Binding { model.plan?.length ?? plan.length } set: { model.plan?.length = $0 }, in: 900...max(900, day.end(model.calendar).timeIntervalSince(plan.start)), step: 900) {
                                    Text(Spanish.duration(plan.length)).monospacedDigit().contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: type.isAccessibilitySize ? .leading : .trailing).accessibilityIdentifier("plan-dura")
                                }.accessibilityLabel("Dura")
                            }
                            // Only one already there, and in a single row: the tasks stay in sight. A past block keeps its own day until another is chosen.
                            if let block {
                                let first = min(model.today, Day(block.start, model.calendar)), last = max(model.lastDay, day)
                                line {
                                    if let next = model.saved.tomorrow(block, now: model.now, model.calendar) {
                                        Button(Spanish.tomorrow(next, model.calendar)) { model.close(); model.move(block.id, start: next.same) }.buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.primary).lineLimit(type.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.8)
                                            .disabled(model.planTouched).accessibilityIdentifier("ficha-Mañana")
                                    } else { Text("Día") }
                                    if !type.isAccessibilitySize { Spacer(minLength: 8) }
                                    DatePicker("Día", selection: Binding { model.plan?.start ?? plan.start } set: { model.replan($0) }, in: first.start(model.calendar)...last.end(model.calendar).addingTimeInterval(-900), displayedComponents: .date).labelsHidden().fixedSize().accessibilityIdentifier("plan-dia")
                                }
                            }
                        }
                    }
                    // Like the controls in Settings: what is in, and what can go in.
                    let choices = model.choices, inside = choices.filter { plan.tasks.contains($0.id) }, live = phase == .running || phase == .paused
                    if !inside.isEmpty { Section("En este bloque") { ForEach(inside) { row($0, on: true, live: live) } } }
                    Section("Añadir") {
                        Label { TextField("Tarea nueva", text: $fresh, axis: .vertical).focused($writing).submitLabel(.done).accessibilityIdentifier("plan-nueva")
                            // Return as a line, like the title's: a one-line field lets the keyboard go, and the sheet fell to the middle and came back.
                            .onChange(of: fresh) { old, new in
                                let (ended, rest) = ReturnKey.read(old, new)
                                if let ended { fresh = ended; add() }
                                if fresh != rest { fresh = rest }
                            } } icon: { Image(systemName: "plus.circle.fill").foregroundStyle(.secondary) }
                        ForEach(choices.filter { !plan.tasks.contains($0.id) && !$0.task.done }) { row($0, on: false, live: live) }
                    }
                    if let block, !live { Section { Button("Quitar del día", role: .destructive) { model.remove(block) }.tint(.red).accessibilityIdentifier("ficha-Quitar") } }
                }
                .labelStyle(RowLabel()).navigationTitle(plan.id == nil ? "¿Qué haces a las \(plan.start.clock)?" : block?.title ?? "").navigationSubtitle(Spanish.when(Day(plan.start, model.calendar), today: model.today, model.calendar).capitalizedFirst + (plan.tasks.isEmpty ? "" : plan.tasks.count == 1 ? " · 1 tarea" : " · \(plan.tasks.count) tareas")).toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { if model.planTouched { leaving = true } else { model.close() } }.confirmationDialog("¿Descartar lo escrito?", isPresented: $leaving) { discard }.accessibilityIdentifier("cancelar") }
                    ToolbarItem(placement: .confirmationAction) { Button(plan.id == nil ? "Poner" : "Guardar", systemImage: "checkmark") { add(); model.savePlan() }.accessibilityIdentifier("plan-guardar") }
                    if let block, let phase { actions(block, phase) }
                }
            }
            // Not by the finger with something written in it: it leaves by its buttons, that ask.
            .interactiveDismissDisabled(model.planTouched)
            .onAppear { fresh = model.planText }
            .onChange(of: fresh) { model.planText = fresh; model.keepPlan() }.onChange(of: model.plan) { model.keepPlan() }
            .presentationDetents([.medium, .large])
            // With «Descartar» asked, a touch on the day behind has to answer it: let through, it closed nothing.
            .presentationBackgroundInteraction(leaving ? .disabled : .enabled(upThrough: .medium))
        }
    }
    @ToolbarContentBuilder private func actions(_ block: Block, _ phase: Phase) -> some ToolbarContent {
        if phase == .running || phase == .paused {
            ToolbarItemGroup(placement: .bottomBar) {
                Button("+15 min") { first { model.close(); model.extend(block) } }.accessibilityIdentifier("ficha-+15 min")
                Button(phase == .paused ? "Seguir" : "Pausar") { first { model.close(); model.togglePause() } }.accessibilityIdentifier("ficha-pausar")
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) { Button("Terminar") { add(); let written = written; first { model.finish(written: written) } }.accessibilityIdentifier("ficha-Terminar") }
        } else {
            ToolbarSpacer(.flexible, placement: .bottomBar)
            if phase == .missed {
                if let to = model.saved.later(block, now: model.now, model.calendar) {
                    // What is half changed here is kept with the tick, never lost to a move.
                    ToolbarItem(placement: .bottomBar) { Button(Spanish.move(block, to: to, now: model.now, model.calendar)) { model.moveLater(block.id, to: to) }.disabled(model.planTouched).accessibilityLabel(Spanish.move(block, to: to, now: model.now, model.calendar, whole: true)).accessibilityIdentifier("ficha-Mover") }
                    ToolbarSpacer(.fixed, placement: .bottomBar)
                }
                ToolbarItem(placement: .bottomBar) { Button("Lo hice") { add(); let written = written; model.planAtItsHour(); first { model.didIt(block.id, written: written) } }.accessibilityIdentifier("ficha-Lo hice") }
            }
            else { ToolbarItem(placement: .bottomBar) { Button("Empezar") { add(); model.savePlan(starting: true) }.accessibilityIdentifier("ficha-Empezar") } }
        }
    }
    private func row(_ choice: DayModel.Choice, on: Bool, live: Bool) -> some View {
        let task = choice.task, completes = on && live && model.saved.task(task.id) != nil
        return Button { if completes { model.step(task) } else { model.pick(task.id) } } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title).strikethrough(task.done).foregroundStyle(task.done ? .secondary : .primary)
                    if let detail = choice.detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                }
            } icon: {
                if completes { Check(on: task.done) } else { Image(systemName: on ? "minus.circle.fill" : "plus.circle.fill").symbolRenderingMode(.multicolor) }
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }.buttonStyle(.plain)
            .swipeActions { if completes { Button("Quitar", systemImage: "minus.circle") { model.pick(task.id) }.labelStyle(.automatic).tint(.gray) } }
            .accessibilityElement(children: .ignore).accessibilityLabel((completes ? (task.done ? "Desmarcar " : "Completar ") : on ? "Quitar " : "Añadir ") + [task.title, choice.detail ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityIdentifier("elegir-\(task.id)")
    }
    private var discard: some View { Button("Descartar", role: .destructive) { model.discardPlan() } }
    private var written: Set<String> { Set(model.plan?.fresh.map(\.id) ?? []) }
    /// What is written goes with it.
    private func first(_ action: () -> Void) { add(); if model.planSaved() { action() } }
    private func add() {
        let text = fresh.trimmingCharacters(in: .whitespacesAndNewlines); fresh = ""; model.planText = ""
        if !text.isEmpty { model.add(text) }
    }
}

import PhoneCore
import SwiftUI
import TasksDomain

/// A task: everything about it is changed here, and kept as it changes.
struct TaskSheet: View {
    @Environment(DayModel.self) private var model
    var task: TaskEntry
    @State private var title: TitleEdit
    @State private var selection: TextSelection?
    @State private var picking = false
    @State private var tall: CGFloat = 320
    @FocusState private var naming: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric private var icon: CGFloat = 24

    /// With its title from the first frame: written a moment later, the sheet grew after it was up.
    init(task: TaskEntry) { self.task = task; _title = State(initialValue: TitleEdit(task.title)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // With very large text it goes over the title, that needs the whole line for its words.
                if type.isAccessibilitySize { done.frame(maxWidth: .infinity, alignment: .trailing); name.padding(.top, -4) }
                else { HStack(alignment: .top, spacing: 12) { name.padding(.top, 6); done } }
                VStack(spacing: 0) { rows }.background(.fill.tertiary, in: .rect(cornerRadius: 22, style: .continuous)).buttonStyle(.plain)
                // The last thing, and quiet: at the top it was where one looks for a way out.
                Button { model.remove(task) } label: { Label("Borrar tarea", systemImage: "trash").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }
                    .buttonStyle(.plain).padding(.vertical, -10).accessibilityIdentifier("ficha-Borrar")
            }
            .padding(.horizontal, 20).padding(.top, 20)
            // The sheet is as tall as what it holds.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
        .scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden).presentationDetents([.height(tall)]).presentationDragIndicator(.hidden)
        // Through the glass, what is behind was a stain among its rows: the red of the number of tasks.
        .presentationBackground(Color.surface)
        // It opens to go on writing; the next tap puts the cursor where it falls.
        .onChange(of: naming) { if naming { DispatchQueue.main.async { selection = TextSelection(insertionPoint: title.text.endIndex) } } }
        .onDisappear { keep() }
        // A change from the Mac does not step on what is being written; and what is written is kept if the app is left.
        .onChange(of: task.title) { title.arrived(task.title) }
        .onChange(of: phase) { if phase != .active { keep() } }
        .onChange(of: task.due) { if task.due == nil { picking = false } }
    }
    /// Only what he wrote: untouched, the name it has now on the Mac stays.
    private func keep() { if let written = title.change { model.rename(task, written); title.saved(as: model.saved.task(task.id)?.title) } }
    /// Another day of the month is a choice, and the calendar goes; the wheel of months and years only changes those, and it stays to choose the day.
    /// From the 31st they may bring the last of a shorter month: that is not a choice either.
    private func pick(_ day: Day) {
        guard task.repeats != true else { return }
        let old = task.due, short = old.map { $0.month != day.month && $0.day > day.day && day.adding(1, model.calendar).day == 1 } ?? false
        let chosen = old?.day != day.day && !short; model.setDue(task, day)
        if chosen { withAnimation(Move.smooth) { picking = false } }
    }
    private var done: some View {
        Button("Listo", systemImage: "checkmark") { model.close() }.buttonStyle(.glassProminent).tint(.white).foregroundStyle(.black).labelStyle(.iconOnly).buttonBorderShape(.circle).controlSize(.large).accessibilityIdentifier("listo")
    }
    private var name: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Button { if task.done { model.step(task) } else { model.done(task) } } label: { Check(on: task.done).font(.title2).contentShape(.rect.inset(by: -8)) }.buttonStyle(.plain).accessibilityLabel(task.done ? "Desmarcar" : "Completar").accessibilityIdentifier("ficha-Hecha")
            VStack(alignment: .leading, spacing: 4) {
                TextField("Título", text: $title.text, selection: $selection, axis: .vertical).font(.title2.weight(.semibold)).focused($naming).submitLabel(.done).accessibilityIdentifier("tarea-titulo")
                    .onChange(of: title.text) { if title.text.contains("\n") { title.text = title.text.replacingOccurrences(of: "\n", with: ""); naming = false; keep() } }
                if !task.project.isEmpty { Text(task.project).foregroundStyle(.secondary) }
            }
        }
    }
    /// Each thing in its row, what it is at one end and what it says at the other: a value is not mistaken for something to press.
    @ViewBuilder private var rows: some View {
        let bucket = model.bucket(task)
        if model.held(task) { row("Estado", "circle.fill", "En curso", mark: .doing, arrow: nil).accessibilityElement(children: .ignore).accessibilityLabel("Estado, En curso").accessibilityIdentifier("tarea-estado") }
        else {
            Menu {
                Button("Siguiente", systemImage: bucket == .next ? "checkmark" : "arrow.right") { model.place(task, .next) }
                Button("En curso", systemImage: bucket == .doing ? "checkmark" : "play.fill") { model.place(task, .doing) }
                Button("Más tarde…", systemImage: TaskBucket.later.contains(bucket) ? "checkmark" : "clock") { model.askLater(task) }
            } label: { row("Estado", "circle.fill", bucket.name, mark: bucket.color, arrow: "chevron.up.chevron.down") }.accessibilityLabel("Estado, " + bucket.name).accessibilityIdentifier("tarea-estado")
        }
        Divider().padding(.leading, 50)
        let due = task.due.map { Spanish.when($0, today: model.today, model.calendar).capitalizedFirst }, urgency = task.priority.map { ["Alta", "Media", "Baja"][max(0, min(2, $0 - 1))] }
        if task.repeats == true, let due {
            // Its day is set by what it repeats: another one here would be only this time, and it is not said.
            row("Se repite", "repeat", due, mark: urgent, arrow: nil).accessibilityElement(children: .ignore).accessibilityLabel("Se repite, " + due).accessibilityIdentifier("tarea-repite")
        } else {
            Menu {
                DueButtons(task: task)
                Button(picking ? "Cerrar el calendario" : "Elegir día…", systemImage: "calendar.badge.plus") { if task.due == nil { model.setDue(task, model.today) }; withAnimation(Move.smooth) { picking.toggle() } }
            } label: { row("Fecha", "calendar", due ?? "Ninguna", mark: urgent, arrow: "chevron.up.chevron.down") }
                .accessibilityLabel("Fecha, " + (due ?? "ninguna")).accessibilityIdentifier("tarea-fecha")
            if picking, let due = task.due {
                DatePicker("Día", selection: Binding { due.start(model.calendar) } set: { pick(Day($0, model.calendar)) }, displayedComponents: .date).datePickerStyle(.graphical).tint(.orange).padding(.horizontal, 10).transition(.opacity)
            }
        }
        Divider().padding(.leading, 50)
        if !model.plans.isEmpty {
            let plan = model.agenda.plan(of: task.id)
            Menu {
                ForEach(model.plans) { one in Button(one.title + ", " + PlanDays.text(one, model), systemImage: one.id == plan?.id ? "checkmark" : "calendar") { model.put(task, in: one) } }
                if plan != nil { Button("Nada en concreto", systemImage: "minus") { model.put(task, in: nil) } }
            } label: { row("Para", "flag", plan?.title ?? "Nada en concreto", mark: plan == nil ? nil : .amber, arrow: "chevron.up.chevron.down") }.accessibilityLabel("Para, " + (plan?.title ?? "nada en concreto")).accessibilityIdentifier("tarea-para")
            Divider().padding(.leading, 50)
        }
        Menu { Picker("Prioridad", selection: Binding { task.priority ?? 4 } set: { model.setPriority(task, $0 == 4 ? nil : $0) }) { PriorityNames() } }
            label: { row("Prioridad", "exclamationmark", urgency ?? "Ninguna", mark: task.priority == nil ? nil : .orange, arrow: "chevron.up.chevron.down") }
            .accessibilityLabel(urgency.map { "Prioridad " + $0.lowercased() } ?? "Sin prioridad").accessibilityIdentifier("prioridad")
        Divider().padding(.leading, 50)
        if model.canAddToRunning(task) {
            Button { model.addToRunning(task) } label: { row("Bloque en curso", "plus", "Añadir", mark: nil) }
                .accessibilityLabel("Añadir al bloque en curso").accessibilityIdentifier("ficha-añadir-al-bloque")
        }
        Button { model.openPlan(for: task) } label: { row("Nuevo bloque", "calendar.badge.plus", "Preparar", mark: nil) }.accessibilityLabel("Preparar bloque").accessibilityIdentifier("ficha-Poner hora")
        if let link = task.link, let name = task.linkName {
            Divider().padding(.leading, 50)
            Link(destination: link) { row("Enlace", "link", name, mark: nil) }.accessibilityLabel("Abrir el enlace, " + name).accessibilityIdentifier("ficha-abrir")
        }
    }
    private var urgent: Color? { task.due.map { $0 < model.today ? Color.red : $0 == model.today ? .orange : .primary } }
    /// `mark`: the colour of its symbol, when it has something to say.
    private func row(_ name: String, _ symbol: String, _ value: String, mark: Color?, arrow: String? = "chevron.right") -> some View {
        // With large text the value goes under its name: beside it, it was cut.
        let under = type > .xLarge, line = under ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
        return HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(mark ?? .secondary).frame(width: icon)
            line {
                Text(name).foregroundStyle(under ? .secondary : .primary)
                if !under { Spacer(minLength: 0) }
                Text(value).fontWeight(.medium).foregroundStyle(.primary).lineLimit(under ? nil : 1).multilineTextAlignment(.leading)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: arrow ?? "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).opacity(arrow == nil ? 0 : 1)
        }.padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 50).contentShape(.rect)
    }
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
                            let maxLength = max(900, day.end(model.calendar).timeIntervalSince(plan.start))
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach([(30, "30 min"), (60, "1 h"), (90, "1 h 30"), (120, "2 h"), (180, "3 h")], id: \.0) { minutes, label in
                                        let seconds = TimeInterval(minutes * 60), active = Int(round(plan.length / 60)) == minutes
                                        Button(label) { model.plan?.length = min(seconds, maxLength) }
                                            .buttonStyle(.bordered).buttonBorderShape(.capsule)
                                            .tint(active ? .orange : .secondary)
                                            .disabled(seconds > maxLength)
                                            .accessibilityIdentifier("plan-dur-\(minutes)")
                                    }
                                }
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
                    if !inside.isEmpty { Section("En este bloque") { ForEach(inside) { row($0, on: true, completes: live && block?.tasks.contains($0.id) == true) } } }
                    Section("Añadir") {
                        Label { TextField("Tarea nueva", text: $fresh, axis: .vertical).focused($writing).submitLabel(.done).accessibilityIdentifier("plan-nueva")
                            // Return as a line, like the title's: a one-line field lets the keyboard go, and the sheet fell to the middle and came back.
                            .onChange(of: fresh) { old, new in
                                let (ended, rest) = ReturnKey.read(old, new)
                                if let ended { fresh = ended; add() }
                                if fresh != rest { fresh = rest }
                            } } icon: { Image(systemName: "plus.circle.fill").foregroundStyle(.secondary) }
                        ForEach(choices.filter { !plan.tasks.contains($0.id) && !$0.task.done }) { row($0, on: false, completes: false) }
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
            .presentationDetents([.medium, .large]).presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
    }
    @ToolbarContentBuilder private func actions(_ block: Block, _ phase: Phase) -> some ToolbarContent {
        if phase == .running || phase == .paused {
            ToolbarItemGroup(placement: .bottomBar) {
                Button("+15 min") { first { model.close(); model.extend(block) } }.accessibilityIdentifier("ficha-+15 min")
                Button(phase == .paused ? "Seguir" : "Pausar") { first { model.close(); model.togglePause() } }.accessibilityIdentifier("ficha-pausar")
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) { Button("Terminar") { first { model.finish() } }.accessibilityIdentifier("ficha-Terminar") }
        } else {
            ToolbarSpacer(.flexible, placement: .bottomBar)
            if phase == .missed {
                if let to = model.saved.later(block, now: model.now, model.calendar) {
                    // What is half changed here is kept with the tick, never lost to a move.
                    ToolbarItem(placement: .bottomBar) { Button(Spanish.move(block, to: to, now: model.now, model.calendar)) { model.moveLater(block.id, to: to) }.disabled(model.planTouched).accessibilityLabel(Spanish.move(block, to: to, now: model.now, model.calendar, whole: true)).accessibilityIdentifier("ficha-Mover") }
                    ToolbarSpacer(.fixed, placement: .bottomBar)
                }
                ToolbarItem(placement: .bottomBar) { Button("Lo hice") { add(); model.planAtItsHour(); first { model.didIt(block.id) } }.accessibilityIdentifier("ficha-Lo hice") }
            }
            else { ToolbarItem(placement: .bottomBar) { Button("Empezar") { add(); model.savePlan(starting: true) }.accessibilityIdentifier("ficha-Empezar") } }
        }
    }
    private func row(_ choice: DayModel.Choice, on: Bool, completes: Bool) -> some View {
        let task = choice.task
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
    /// What is written goes with it.
    private func first(_ action: () -> Void) { add(); if model.planSaved() { action() } }
    private func add() {
        let text = fresh.trimmingCharacters(in: .whitespacesAndNewlines); fresh = ""; model.planText = ""
        if !text.isEmpty { model.add(text) }
    }
}

import PhoneCore
import SwiftUI

/// From his tasks to nobody's and back, where «Hoy» is on the day.
struct FreeSwitch: View {
    @Environment(DayModel.self) private var model
    var body: some View {
        let waiting = model.agenda.nobodys(backlog: false).count
        Button { Haptic.pick(light: true); withAnimation(Move.smooth) { model.showsFree.toggle() } } label: {
            if model.showsFree { Text("Mis tareas") } else { HStack(spacing: 5) { Text("Sin asignar"); if waiting > 0 { Text("\(waiting)").foregroundStyle(.secondary).monospacedDigit() } } }
        }
        .accessibilityLabel(model.showsFree ? "Mis tareas" : waiting == 0 ? "Sin asignar" : "Sin asignar, \(waiting)").accessibilityIdentifier("sin-asignar")
    }
}

/// «Sin asignar»: what the shared boards have that nobody does. What waits to be done, and the Backlog folded under it.
struct FreeList: View {
    @Environment(DayModel.self) private var model
    var body: some View {
        let ready = model.agenda.nobodys(backlog: false), backlog = model.agenda.nobodys(backlog: true)
        List {
            if ready.isEmpty { FreeNote(title: "Todo tiene responsable", detail: "No queda nada por hacer sin asignar.") } else { groups(ready, top: true) }
            if !backlog.isEmpty {
                Button { withAnimation(Move.smooth) { model.backlogOpen.toggle() } } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).rotationEffect(.degrees(model.backlogOpen ? 90 : 0))
                        Text("Backlog · \(backlog.count)").font(.headline); Spacer(minLength: 0)
                    }.foregroundStyle(Color.second).frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(.top, 12).listRowInsets(.vertical, 0).listRowBackground(Color.black).listRowSeparator(.hidden)
                .accessibilityLabel("Backlog, \(backlog.count)").accessibilityValue(model.backlogOpen ? "desplegado" : "plegado").accessibilityIdentifier("backlog")
                if model.backlogOpen { groups(backlog, top: true) }
            }
        }
        .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).scrollContentBackground(.hidden).background(.black).modifier(FadesUnderBar())
        .navigationTitle("Sin asignar").toolbarTitleDisplayMode(.inlineLarge)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { FreeSwitch() } }
    }
    private func groups(_ list: [FreeTask], top: Bool) -> some View {
        let all = [(1, "P1"), (2, "P2"), (3, "P3"), (4, "Sin prioridad")].map { level, name in (level, name, list.filter { ($0.task.priority ?? 4) == level }) }.filter { !$0.2.isEmpty }
        return ForEach(all, id: \.0) { level, name, tasks in
            Text(name).font(.title3.weight(.bold)).foregroundStyle(level == 4 ? Color.second : .ink).padding(.top, top && level == all[0].0 ? 8 : 20).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
                .listRowInsets(.vertical, 0).listRowBackground(Color.black).listRowSeparator(.hidden)
            ForEach(tasks) { FreeRow(one: $0) }
        }
    }
}

/// His list has run out: the first of nobody's.
struct FreeOffer: View {
    var list: [FreeTask]
    var body: some View { FreeNote(title: "No te queda nada", detail: "Puedes coger una de estas."); ForEach(list) { FreeRow(one: $0) } }
}
private struct FreeNote: View {
    var title: String, detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) { Text(title).font(.title3.weight(.semibold)); Text(detail).font(.subheadline).foregroundStyle(Color.second) }
            .padding(.top, 8).padding(.bottom, 8).listRowInsets(.vertical, 0).listRowBackground(Color.black).listRowSeparator(.hidden)
            .accessibilityElement(children: .combine).accessibilityIdentifier("sin-asignar-nota")
    }
}

/// One of nobody's: as his (`TaskRow`), with its project where the circle would be, and «Asignarme».
struct FreeRow: View {
    @Environment(DayModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    var one: FreeTask
    var body: some View {
        let task = one.task, large = type > .xLarge
        VStack(alignment: .leading, spacing: 8) {
            Button { model.openFree(one.id) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 11) {
                    Image(systemName: TaskRow.symbol(task.project)).font(.subheadline).foregroundStyle(Color.second).frame(width: 22).accessibilityHidden(true)
                    Text(task.title).fontWeight(.medium).foregroundStyle(Color.ink).multilineTextAlignment(.leading).lineLimit(large ? nil : 3).frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(.rect)
            }.buttonStyle(.plain).accessibilityLabel(spoken).accessibilityHint("Abre lo que dice").accessibilityIdentifier("libre-\(one.id)")
            let line = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            line {
                HStack(spacing: 6) {
                    Text(task.project).foregroundStyle(Color.second).lineLimit(1)
                    if let due = task.due { DueText(due: due).fixedSize() }
                }.font(.subheadline).accessibilityHidden(true)
                if !large { Spacer(minLength: 0) }
                TakeButton(one: one)
            }.padding(.leading, 33)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.surface)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 0.5)))
        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)).listRowBackground(Color.black).listRowSeparator(.hidden)
        .swipeActions(edge: .leading) { Button("Asignarme", systemImage: "person.badge.plus") { model.take(one) }.tint(.orange) }
    }
    private var spoken: String {
        let task = one.task
        return [task.title, task.priority.map { "prioridad " + ["alta", "media", "baja"][max(0, min(2, $0 - 1))] } ?? "", task.project, task.due.map { Spanish.due($0, today: model.today, model.calendar) } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
private struct TakeButton: View {
    @Environment(DayModel.self) private var model
    var one: FreeTask
    var body: some View {
        Button("Asignarme") { withAnimation(Move.smooth) { model.take(one) } }.font(.subheadline.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small).tint(.white)
            .contentShape(.rect.inset(by: -8)).accessibilityLabel("Asignarme \(one.task.title)").accessibilityIdentifier("asignarme-\(one.id)")
    }
}

/// What it is, before taking it.
struct FreeSheet: View {
    @Environment(DayModel.self) private var model
    var one: FreeTask
    @State private var tall: CGFloat = 260
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(one.task.title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader).accessibilityIdentifier("libre-titulo")
                    Text([one.task.project, one.task.priority.map { "P\($0)" } ?? "Sin prioridad", one.backlog ? "Backlog" : "Por hacer"].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(Color.second)
                }
                if let about = one.about { Text(about).foregroundStyle(Color.ink.opacity(0.84)).accessibilityIdentifier("libre-texto") }
                Button { model.take(one) } label: { Text("Asignarme").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity, minHeight: 34) }
                    .buttonStyle(.glassProminent).tint(.white).buttonBorderShape(.capsule).padding(.top, 4).accessibilityIdentifier("ficha-asignarme")
                if let page = one.page { Link(destination: page) { Text("Abrir en Notion").frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect) }.foregroundStyle(Color.second).accessibilityIdentifier("ficha-notion") }
            }
            .padding(.horizontal, 22).padding(.top, 26).padding(.bottom, 8).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
        .scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden).presentationDetents([.height(tall)]).presentationDragIndicator(.visible).presentationBackground(Color.surface)
    }
}

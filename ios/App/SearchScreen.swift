import PhoneCore
import SwiftUI

/// Everything this phone has, by its words: what there is to do, the blocks and the appointments, also what has passed or is done.
/// It needs no network: it is all here.
struct SearchScreen: View {
    @Environment(DayModel.self) private var model
    @State private var query = ""
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            let found = model.drawn.search(query, now: model.now, model.calendar)
            List {
                ForEach(found) { one in
                    switch one {
                    // Still wanted, the keyboard came back while the sheet was going up, and with the phone busy the sheet did not open.
                    case .task(let task): if task.done { done(task) } else { TaskRow(task: task) { typing = false } }
                    case .occasion(let one): occasion(one)
                    }
                }
            }
            .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).scrollContentBackground(.hidden).background(.black).scrollDismissesKeyboard(.immediately)
            .overlay {
                if found.isEmpty {
                    if query.trimmingCharacters(in: .whitespaces).isEmpty { ContentUnavailableView("Busca en tus tareas y tu calendario", systemImage: "magnifyingglass") }
                    // It began empty and the Mac's day is still on its way: that it is not here does not mean it does not exist.
                    else if model.agenda.alone == true { ContentUnavailableView("Aún no ha llegado nada del Mac", systemImage: "icloud", description: Text("Abre Deep Work en el Mac para buscar aquí.")) }
                    else { ContentUnavailableView.search(text: query) }
                }
            }
            .navigationTitle("Buscar").toolbarTitleDisplayMode(.inlineLarge)
            .searchable(text: $query, prompt: "Tareas, bloques y citas").searchFocused($typing)
            // Ready to write: beside the prominent «+», this tab does not bring the keyboard by itself.
            .onAppear { typing = true }
        }
    }
    private func done(_ task: TaskEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { model.step(task) } label: { Check(on: true).font(.body).imageScale(.large).contentShape(.rect.inset(by: -11)) }.buttonStyle(.borderless).accessibilityLabel("Desmarcar \(task.title)")
            Button { typing = false; model.openTask(task.id) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title).multilineTextAlignment(.leading)
                    if !task.project.isEmpty { Text(task.project).font(.subheadline) }
                }.foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.plain).accessibilityLabel(task.title + ", hecha").accessibilityHint("Abre para cambiarla").accessibilityIdentifier("tarea-\(task.id)")
        }.frame(minHeight: 30).listRowInsets(.vertical, 7).listRowBackground(Color.black).listRowSeparator(.hidden)
    }
    private func occasion(_ one: Occasion) -> some View {
        Button { model.show(one) } label: { OccasionRow(one: one) }
            .buttonStyle(.plain).frame(minHeight: 30).listRowInsets(.vertical, 7).listRowBackground(Color.black).listRowSeparator(.hidden)
            .accessibilityElement(children: .combine).accessibilityHint("Abre su día").accessibilityIdentifier("encontrado-\(one.id)")
    }
}
/// «Presentación de Estudio», «Jueves 24 dic · 9:00 – 11:00 · Estudio», with the colour of its hour. What has passed is dimmer.
private struct OccasionRow: View {
    @Environment(DayModel.self) private var model
    var one: Occasion
    private var detail: String {
        let day = Spanish.found(one.day, today: model.today, model.calendar).capitalizedFirst
        let hours = [one.start?.clock, one.end?.clock].compactMap { $0 }.joined(separator: " – ")
        return [day, hours, one.project].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            // As wide as the circle of a task: one column of marks and one of words.
            Check(on: false).font(.body).imageScale(.large).hidden().overlay { mark }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(one.title).foregroundStyle(one.past ? Color.secondary : Color.primary)
                Text(detail).font(.subheadline.monospacedDigit()).foregroundStyle(Color.secondary)
            }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        }.contentShape(.rect)
    }
    @ViewBuilder private var mark: some View {
        switch one.kind {
        case .block: bar(Color.hour(one.start?.hour ?? 12))
        case .event: bar(Color.quiet)
        case .date: Image(systemName: "bell").foregroundStyle(Color.secondary)
        case .yearly: Image(systemName: "gift").foregroundStyle(Color.secondary)
        }
    }
    private func bar(_ color: Color) -> some View { Capsule().fill(color).frame(width: 4, height: 22).opacity(one.past ? 0.4 : 1) }
}
extension DayModel {
    /// Its day at its hour, all at once; what lasts all day is over the hours.
    func show(_ one: Occasion) {
        Telling.together {
            show(one.day)
            if let start = one.start { scroll(to: start) }
            tab = .day
        }
    }
}

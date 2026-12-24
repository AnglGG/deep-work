import ActivityKit
import AppIntents
import PhoneCore
import SwiftUI
import WidgetKit

struct JottedLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: JottedActivity.self) { context in
            Card(state: context.state).padding(18).activityBackgroundTint(Color(hex: 0x161618)).activitySystemActionForegroundColor(.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { Card(state: context.state).padding(.horizontal, 6) }
            } compactLeading: { Image(systemName: context.state.hearing != nil ? "mic.fill" : context.state.word != nil ? "mic.slash" : context.state.undone ? "arrow.uturn.backward" : "checkmark").foregroundStyle(Color.ink).accessibilityLabel(Card.title(context.state)) }
            compactTrailing: { Group { if let hearing = context.state.hearing { Wave(hearing: hearing, bars: 6).frame(width: 30, height: 18) } else if context.state.count > 0 { Text("\(context.state.count)").monospacedDigit() } }.foregroundStyle(Color.ink).accessibilityHidden(true) }
            minimal: { Image(systemName: context.state.hearing != nil ? "mic.fill" : "checkmark").foregroundStyle(Color.ink).accessibilityLabel(Card.title(context.state)) }
        }
    }
}
private struct Card: View {
    var state: JottedActivity.ContentState
    static func title(_ state: JottedActivity.ContentState) -> String { state.hearing != nil ? "Escuchando" : state.word ?? (state.undone ? "Quitado" : state.count == 1 ? "Apuntado" : "\(state.count) cosas apuntadas") }
    var body: some View {
        if let hearing = state.hearing { Hearing(hearing: hearing) } else if let word = state.word { Label(word, systemImage: "mic.slash").font(.headline).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading) } else { written }
    }
    private var written: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(Self.title(state)).font(.headline)
                Spacer(minLength: 8)
                if !state.undone {
                    Button(intent: UndoJottedIntent()) { Text("Deshacer").font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 34).background(Color.control, in: .capsule).contentShape(.rect) }.buttonStyle(.plain)
                }
            }.padding(.bottom, 2)
            if !state.undone {
                ForEach(state.items) { one in
                    HStack(alignment: .firstTextBaseline, spacing: 11) {
                        Mark(hour: one.hour, color: one.hour.map { .hour($0) } ?? .quiet, size: 16)
                        Text(one.title).font(.callout).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(one.place).font(.subheadline.monospacedDigit()).foregroundStyle(Color.tone(one)).fixedSize()
                    }.accessibilityElement(children: .ignore).accessibilityLabel("\(one.title), \(one.said)")
                }
                if state.count > state.items.count { Text("y \(state.count - state.items.count) más").font(.subheadline).foregroundStyle(Color.second) }
            }
        }.foregroundStyle(Color.ink)
    }
}

/// What is being said, big: each thing in its line, and the last one still in grey until its day or its hour lights it.
private struct Hearing: View {
    var hearing: JottedActivity.Hearing
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if hearing.done.isEmpty && hearing.now.isEmpty { Text("Te escucho").font(.title2.weight(.semibold)).foregroundStyle(Color.second) }
            ForEach(Array(hearing.done.enumerated()), id: \.offset) { Text($0.element).font(.title2.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.7) }
            if !hearing.now.isEmpty { Text(hearing.now).font(.title2.weight(.semibold)).foregroundStyle(hearing.tone.map { Color.tone($0) } ?? Color.second).lineLimit(3).minimumScaleFactor(0.7) }
            Wave(hearing: hearing, bars: 22).frame(height: 38).padding(.top, 6)
        }.foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
private struct Wave: View {
    var hearing: JottedActivity.Hearing, bars: Int
    var body: some View {
        let level = hearing.level.isEmpty ? [Double](repeating: 0.08, count: bars) : Array(hearing.level.suffix(bars)), hour = hearing.tone?.hour ?? 10
        GeometryReader { room in
            HStack(spacing: 4) { ForEach(Array(level.enumerated()), id: \.offset) { Capsule().frame(height: max(4, room.size.height * min(1, 0.12 + $0.element))) } }.frame(maxHeight: .infinity)
        }.foregroundStyle(LinearGradient.sky(hour, hour + 6, .leading, .trailing)).accessibilityHidden(true)
    }
}

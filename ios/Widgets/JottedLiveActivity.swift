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
            } compactLeading: { Image(systemName: context.state.undone ? "arrow.uturn.backward" : "checkmark").foregroundStyle(Color.ink).accessibilityLabel(Card.title(context.state)) }
            compactTrailing: { Text("\(context.state.count)").monospacedDigit().foregroundStyle(Color.ink).accessibilityHidden(true) }
            minimal: { Image(systemName: "checkmark").foregroundStyle(Color.ink).accessibilityLabel(Card.title(context.state)) }
        }
    }
}
private struct Card: View {
    var state: JottedActivity.ContentState
    static func title(_ state: JottedActivity.ContentState) -> String { state.undone ? "Quitado" : state.count == 1 ? "Apuntado" : "\(state.count) cosas apuntadas" }
    var body: some View {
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

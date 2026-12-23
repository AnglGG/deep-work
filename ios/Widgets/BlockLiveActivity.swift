import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import DayDomain

/// The running block on the lock screen and in the Dynamic Island.
struct BlockLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BlockActivity.self) { context in
            LockCard(state: context.state, over: context.isStale).activityBackgroundTint(.black).activitySystemActionForegroundColor(.ink)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 0) { Text(s.title).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7); Until(state: s, over: context.isStale) }.padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) { Left(state: s, over: context.isStale, size: 32).padding(.trailing, 6) }
                DynamicIslandExpandedRegion(.bottom) { VStack(spacing: 12) { Level(state: s, over: context.isStale); if !context.isStale { Buttons(state: s, capture: false) } }.padding(.horizontal, 6).padding(.top, 4) }
            } compactLeading: {
                Dot(state: s).padding(.leading, 2)
            } compactTrailing: {
                Left(state: s, over: context.isStale, size: 14, weight: .semibold).frame(maxWidth: 58)
            } minimal: { Dot(state: s) }
                .keylineTint(.hour(s.from))
        }
    }
}
private struct LockCard: View {
    var state: BlockActivity.ContentState, over: Bool
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) { Text(state.title).font(.system(size: 19, weight: .semibold)).lineLimit(1); Until(state: state, over: over) }
                Spacer(minLength: 0)
                Left(state: state, over: over, size: 40)
            }
            Level(state: state, over: over).padding(.top, 12).padding(.bottom, 14)
            Buttons(state: state, capture: true, over: over)
        }.foregroundStyle(Color.ink).padding(18)
    }
}
private struct Until: View {
    var state: BlockActivity.ContentState, over: Bool
    var body: some View {
        Text(over ? "Tiempo cumplido" : state.paused != nil ? "En pausa" : "hasta las \(Place.now(state.end).clock)").font(.system(size: 15)).foregroundStyle(Color(hex: 0xA1A1A6)).lineLimit(1).minimumScaleFactor(0.7)
    }
}
private struct Left: View {
    var state: BlockActivity.ContentState, over: Bool, size: CGFloat, weight: Font.Weight = .light
    var body: some View {
        Group {
            if over { Text("0:00") }
            else if let paused = state.paused { Text(clock(state.end.timeIntervalSince(paused))) }
            else { Text(timerInterval: min(Date(), state.end)...state.end, countsDown: true) }
        }.font(.system(size: size, weight: weight).monospacedDigit()).tracking(size > 20 ? -0.04 * size : 0).multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.6)
    }
    private func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds)); return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
private struct Level: View {
    var state: BlockActivity.ContentState, over: Bool
    var body: some View {
        // The system's bar moves alone; it only gives the shape, the sky gives the colour.
        ZStack {
            Capsule().fill(Color(hex: 0x2A2A2C))
            LinearGradient.sky(state.from, state.to, .leading, .trailing).mask {
                if over { Capsule() } else if let paused = state.paused { bar { ProgressView(value: max(0, paused.timeIntervalSince(state.start)), total: max(1, state.end.timeIntervalSince(state.start))) } }
                else { bar { ProgressView(timerInterval: state.start...max(state.start, state.end), countsDown: false, label: {}, currentValueLabel: {}) } }
            }
        }.frame(height: 12).clipShape(.capsule).accessibilityHidden(true)
    }
    private func bar<V: View>(@ViewBuilder _ view: () -> V) -> some View { view().progressViewStyle(.linear).tint(.white).scaleEffect(x: 1, y: 4) }
}
private struct Dot: View {
    var state: BlockActivity.ContentState
    var body: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(LinearGradient.sky(state.from, state.to)).frame(width: 15, height: 18)
            .overlay { if state.paused != nil { Image(systemName: "pause.fill").font(.system(size: 9)).foregroundStyle(.black) } }.accessibilityLabel(state.title)
    }
}
private struct Buttons: View {
    var state: BlockActivity.ContentState, capture: Bool, over = false
    var body: some View {
        HStack(spacing: 8) {
            if !over {
                Button(intent: PauseBlockIntent()) { label(state.paused == nil ? "Pausar" : "Seguir") }
                Button(intent: FinishBlockIntent()) { label("Terminar") }
            }
            if capture { Link(destination: URL(string: "deepwork://apuntar")!) { label("Apuntar", main: true) } }
        }.buttonStyle(.plain)
    }
    private func label(_ text: String, main: Bool = false) -> some View {
        Text(text).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(main ? .black : Color.ink).frame(maxWidth: .infinity).frame(height: 44).background(main ? Color.ink : Color(hex: 0x2A2A2C), in: .capsule)
    }
}

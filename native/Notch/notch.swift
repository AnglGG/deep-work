import AppKit
import SwiftUI

/// Live session data mirrored from the web view for the notch capsule.
@MainActor
final class NotchModel: ObservableObject {
    @Published var phase = "ready"
    @Published var remaining = "00:00"
    @Published var progress: Double = 0
    @Published var objective = ""
    @Published var worked = ""
    @Published var audio = false
    @Published var sound = "white"
    @Published var volume = 20.0
    @Published var trackName = ""
    @Published var trackID = ""
    @Published var tracks: [[String: String]] = []
    @Published var audioError = false
    var menuTracking = false
    @Published var interruptions = 0
    @Published var shown = false
    @Published var expanded = false
    @Published var flash = false
    var notchWidth: CGFloat = 0
    var notchHeight: CGFloat = 32

    var hasNotch: Bool { notchWidth > 0 }
    var collapsedSize: CGSize {
        let core = hasNotch ? notchWidth : 0
        let clockExtra = CGFloat(max(0, remaining.count - 5)) * 8
        return CGSize(width: core + (phase == "review" ? 2 * 66 : 2 * 56) + clockExtra * 2, height: notchHeight)
    }
    var expandedSize: CGSize { CGSize(width: max(collapsedSize.width + 60, 420), height: notchHeight + 154) }
    var hiddenSize: CGSize { CGSize(width: hasNotch ? notchWidth : 60, height: notchHeight) }
    var isOpen: Bool { expanded && phase != "review" }
    var size: CGSize { !shown ? hiddenSize : (isOpen ? expandedSize : collapsedSize) }
}

/// Monochrome progress dial: a comet-like arc that brightens towards a glowing head.
struct Dial: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var progress: Double
    var lineWidth: CGFloat
    var dimmed: Bool
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let p = max(0.0001, min(1, progress))
            ZStack {
                Circle().stroke(Color.white.opacity(0.13), lineWidth: lineWidth)
                Circle().trim(from: 0, to: p)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [Color.white.opacity(0.25), .white]), center: .center,
                            startAngle: .degrees(0), endAngle: .degrees(360 * p)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                Circle().fill(Color.white)
                    .frame(width: lineWidth * 1.7, height: lineWidth * 1.7)
                    .shadow(color: .white.opacity(0.9), radius: lineWidth * 1.2)
                    .shadow(color: .white.opacity(0.5), radius: lineWidth * 3)
                    .offset(y: -side / 2)
                    .rotationEffect(.degrees(360 * p))
                    .opacity(progress > 0.002 ? 1 : 0)
            }
            .frame(width: side, height: side)
            .opacity(dimmed ? 0.4 : 1)
            .animation(reduceMotion ? nil : .linear(duration: 0.95), value: progress)
            .animation(.easeOut(duration: 0.3), value: dimmed)
        }
    }
}

struct RoundButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let symbol: String
    let label: String
    let help: String
    var badge: Int = 0
    var prominent = false
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    Circle().fill(prominent ? Color.white : Color.white.opacity(hovering ? 0.2 : 0.11))
                        .overlay(
                            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(
                                prominent ? Color.black : Color.white.opacity(0.9))
                        )
                        .frame(width: 32, height: 32)
                    if badge > 0 {
                        Text("\(badge)").font(.system(size: 9, weight: .bold).monospacedDigit()).foregroundStyle(.black)
                            .frame(minWidth: 14, minHeight: 14).background(Circle().fill(Color.white)).offset(
                                x: 4, y: -3
                            )
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text(label).font(.system(size: 9, weight: .medium)).foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1).fixedSize().multilineTextAlignment(.center)
            }
            .frame(minWidth: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.6), value: badge)
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1).animation(
            .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct NotchView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: NotchModel
    let act: (String) -> Void
    @Namespace private var space
    private let spring = Animation.spring(response: 0.46, dampingFraction: 0.8)

    var body: some View {
        let size = model.size
        let radius: CGFloat = model.isOpen ? 28 : 12
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous)
                    .fill(Color.black)
                Group {
                    if model.isOpen { expanded } else { collapsed }
                }
                .opacity(model.shown ? 1 : 0)
                .blur(radius: model.shown || reduceMotion ? 0 : 6)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(
                UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous)
            )
            .contentShape(Rectangle())
            .onTapGesture { if model.phase == "review" { act("open") } }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? nil : spring, value: model.shown)
        .animation(reduceMotion ? nil : spring, value: model.expanded)
        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.6), value: model.phase)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.55), value: model.flash)
        .preferredColorScheme(.dark)
    }

    private var paused: Bool { model.phase == "paused" }

    private var collapsed: some View {
        HStack(spacing: 0) {
            ZStack {
                if model.phase == "review" {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                } else if model.flash {
                    Text("+1").font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundStyle(.white)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                } else {
                    Dial(progress: model.progress, lineWidth: 2.2, dimmed: paused)
                        .matchedGeometryEffect(id: "dial", in: space)
                        .frame(width: 17, height: 17)
                }
            }
            .frame(width: (model.collapsedSize.width - model.notchWidth) / 2, height: model.notchHeight)
            Color.clear.frame(width: model.notchWidth)
            Group {
                if model.phase == "review" {
                    Text(model.worked).font(.system(size: 12, weight: .medium))
                } else {
                    HStack(spacing: 4) {
                        if paused {
                            Image(systemName: "pause.fill").font(.system(size: 7, weight: .bold)).transition(
                                .scale.combined(with: .opacity))
                        }
                        Text(model.remaining).font(.system(size: 13, weight: .medium).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                            .matchedGeometryEffect(id: "time", in: space)
                    }
                    .opacity(paused ? 0.55 : 1)
                }
            }
            .foregroundStyle(.white).lineLimit(1).fixedSize()
            .frame(width: (model.collapsedSize.width - model.notchWidth) / 2)
        }
        .frame(height: model.notchHeight)
    }

    private var expanded: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: model.notchHeight)
            HStack(spacing: 18) {
                ZStack {
                    Dial(progress: model.progress, lineWidth: 3.4, dimmed: paused)
                        .matchedGeometryEffect(id: "dial", in: space)
                    VStack(spacing: 1) {
                        Text(model.remaining).font(.system(size: 17, weight: .medium).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                            .matchedGeometryEffect(id: "time", in: space)
                        Text(paused ? "en pausa" : "quedan").font(.system(size: 8.5, weight: .medium)).foregroundStyle(
                            Color.white.opacity(0.45))
                    }
                    .foregroundStyle(Color.white.opacity(paused ? 0.6 : 1))
                }
                .frame(width: 78, height: 78)
                VStack(alignment: .leading, spacing: 7) {
                    Text(model.objective).font(.system(size: 13, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                        .truncationMode(.tail)
                    Text("Llevas \(model.worked)").font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.45))
                    HStack(spacing: 8) {
                        RoundButton(
                            symbol: model.phase == "running" ? "pause.fill" : "play.fill",
                            label: model.phase == "running" ? "Pausar" : "Seguir",
                            help: model.phase == "running" ? "Pausar" : "Continuar", prominent: true
                        ) { act("toggle") }
                        RoundButton(
                            symbol: "plus", label: "Distraído", help: "Me he distraído", badge: model.interruptions
                        ) { act("distraction") }
                        .disabled(model.phase != "running").opacity(model.phase == "running" ? 1 : 0.4)
                        RoundButton(
                            symbol: model.audio ? "speaker.wave.2.fill" : "speaker.slash.fill",
                            label: model.audioError ? "Reintentar" : "Sonido",
                            help: model.audio ? "Pausar sonido" : "Reproducir sonido"
                        ) { act("sound") }.disabled(model.sound == "silent")
                        RoundButton(symbol: "stop.fill", label: "Terminar", help: "Terminar sesión") { act("finish") }
                    }
                    .padding(.top, 3)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .padding(.top, 4)
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            HStack(spacing: 12) {
                Menu {
                    Button("Ruido blanco") { act("sound:white") }
                    Button("Ruido rosa") { act("sound:pink") }
                    Button("Ruido marrón") { act("sound:brown") }
                    Button("YouTube · mi lista") { act("sound:youtube") }
                    Button("Mi música local") { act("sound:music") }
                    Divider()
                    ForEach(model.tracks, id: \.self) { track in
                        Button(track["title"] ?? "Música") { act("music-track:" + (track["id"] ?? "")) }
                    }
                    Divider()
                    Button("Silencio") { act("sound:silent") }
                } label: {
                    Text(audioTitle).lineLimit(1).truncationMode(.tail)
                        .font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.7))
                }
                .menuStyle(.borderlessButton)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Elegir sonido o música")
                if model.sound == "music" || model.sound == "youtube" {
                    Button {
                        act("previous")
                    } label: {
                        Image(systemName: "backward.end.fill")
                    }
                    .help("Pista anterior").accessibilityLabel("Pista anterior")
                    Button {
                        act("next")
                    } label: {
                        Image(systemName: "forward.end.fill")
                    }
                    .help("Pista siguiente").accessibilityLabel("Pista siguiente")
                }
                Image(systemName: model.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill").font(
                    .system(size: 9)
                ).foregroundStyle(Color.white.opacity(0.6))
                Slider(value: Binding(get: { model.volume }, set: { act("volume:" + String(Int($0))) }), in: 0...100)
                    .frame(width: 80).tint(.white).controlSize(.mini)
                    .accessibilityLabel("Volumen del sonido")
                    .disabled(model.sound == "silent")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.white.opacity(0.7))
            .padding(.horizontal, 26).padding(.top, 12)
            .frame(height: 32)
        }
    }
    private var audioTitle: String {
        if model.sound == "music" || model.sound == "youtube" {
            return model.trackName.isEmpty ? (model.sound == "youtube" ? "YouTube" : "Música") : model.trackName
        }
        return ["white": "Ruido blanco", "pink": "Ruido rosa", "brown": "Ruido marrón", "silent": "Silencio"][
            model.sound] ?? "Sonido"
    }
}

/// A borderless panel fused with the MacBook notch, visible over full-screen apps on every Space.
@MainActor
final class NotchController {
    let model = NotchModel()
    private var panel: NSPanel?
    private var mouseTimer: Timer?
    private var hideWork: DispatchWorkItem?
    private var lastInterruptions = 0
    var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "notchEnabled")
            refreshVisibility()
        }
    }
    let act: (String) -> Void

    init(act: @escaping (String) -> Void) {
        self.act = act
        enabled = UserDefaults.standard.object(forKey: "notchEnabled") as? Bool ?? true
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main)
        { [weak self] _ in
            MainActor.assumeIsolated { self?.model.menuTracking = true }
        }
        NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.model.menuTracking = false }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
    }

    static func targetScreen() -> NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main }

    static func measure(_ model: NotchModel, on screen: NSScreen) {
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea,
            let right = screen.auxiliaryTopRightArea
        {
            model.notchWidth = screen.frame.width - left.width - right.width
            model.notchHeight = screen.safeAreaInsets.top
        } else {
            model.notchWidth = 0
            model.notchHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
        }
    }

    func update(_ info: [String: Any]) {
        let phase = info["phase"] as? String ?? "ready"
        model.remaining = info["remaining"] as? String ?? model.remaining
        model.progress = info["progress"] as? Double ?? 0
        model.objective = info["objective"] as? String ?? ""
        model.worked = info["worked"] as? String ?? ""
        model.audio = info["audio"] as? Bool ?? false
        model.sound = info["sound"] as? String ?? "white"
        model.volume = info["volume"] as? Double ?? 20
        model.trackName = info["trackName"] as? String ?? ""
        model.trackID = info["trackID"] as? String ?? ""
        model.tracks = info["tracks"] as? [[String: String]] ?? []
        model.audioError = info["audioError"] as? Bool ?? false
        let interruptions = info["interruptions"] as? Int ?? 0
        if interruptions > lastInterruptions, phase == "running" {
            model.flash = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.model.flash = false }
        }
        lastInterruptions = interruptions
        model.interruptions = interruptions
        if model.phase != phase {
            model.phase = phase
            if phase == "review" { model.expanded = false }
        }
        refreshVisibility()
    }

    private func refreshVisibility() {
        let wanted = enabled && model.phase != "ready"
        if wanted {
            hideWork?.cancel()
            if panel == nil { makePanel() }
            layout()
            panel?.orderFrontRegardless()
            if !model.shown { DispatchQueue.main.async { self.model.shown = true } }
            startMouseTracking()
        } else if model.shown || panel?.isVisible == true {
            model.expanded = false
            model.shown = false
            stopMouseTracking()
            let work = DispatchWorkItem { [weak self] in self?.panel?.orderOut(nil) }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
        }
    }

    var debugFrame: NSRect { panel?.frame ?? .zero }
    var tracksMouse = true

    private func makePanel() {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        let host = NSHostingView(rootView: NotchView(model: model, act: act))
        host.sizingOptions = []
        panel.contentView = host
        self.panel = panel
    }

    private func layout() {
        guard let panel, let screen = Self.targetScreen() else { return }
        Self.measure(model, on: screen)
        let size = CGSize(width: model.expandedSize.width + 40, height: model.expandedSize.height + 12)
        panel.setFrame(
            NSRect(
                x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width,
                height: size.height), display: true)
    }

    // Polling keeps the collapsed capsule click-through without global event monitoring permissions.
    private func startMouseTracking() {
        guard mouseTimer == nil else { return }
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackMouse() }
        }
        RunLoop.main.add(timer, forMode: .common)
        mouseTimer = timer
    }
    private func stopMouseTracking() {
        mouseTimer?.invalidate()
        mouseTimer = nil
        panel?.ignoresMouseEvents = true
    }

    private func trackMouse() {
        guard tracksMouse, !model.menuTracking, let panel, let screen = Self.targetScreen() else { return }
        let mouse = NSEvent.mouseLocation
        let current = model.expanded ? model.expandedSize : model.collapsedSize
        let margin: CGFloat = model.expanded ? 14 : 2
        let rect = NSRect(
            x: screen.frame.midX - current.width / 2 - margin, y: screen.frame.maxY - current.height - margin,
            width: current.width + 2 * margin, height: current.height + margin)
        let inside = rect.contains(mouse)
        if model.phase == "review" {
            panel.ignoresMouseEvents = !inside
        } else if inside != model.expanded {
            model.expanded = inside
            panel.ignoresMouseEvents = !inside
        }
    }

    /// Renders the capsule offscreen for verification without touching the user's screen.
    static func snapshot(_ configure: (NotchModel) -> Void, notchWidth: CGFloat, to url: URL) throws {
        let model = NotchModel()
        model.notchWidth = notchWidth
        model.notchHeight = 32
        configure(model)
        let size = CGSize(width: model.expandedSize.width + 40, height: model.expandedSize.height + 12)
        let host = NSHostingView(rootView: NotchView(model: model, act: { _ in }).background(Color(white: 0.55)))
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw NSError(domain: "DeepWork", code: 2)
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "DeepWork", code: 3)
        }
        try png.write(to: url)
    }
}

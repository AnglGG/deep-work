import DayDomain
import PhoneCore
import SwiftUI

/// One field for everything. What it understands lights up, and the card says where it will go.
struct CaptureView: View {
    let agenda: Agenda, now: Date
    @Binding var link: SharedLink?
    @State var text = ""
    @State private var leaving = false
    let cancel: () -> Void, save: (String) -> Void
    /// Where what is half written waits, in case the app is closed meanwhile.
    var draft: UserDefaults?
    /// The page or the words another app shared, as they came: what was written about them waits apart, and only comes back with them.
    var about: String?
    private static let key = "borrador", shared = "borrador-compartido"
    @ScaledMetric(relativeTo: .title2) private var size: CGFloat = 22

    var body: some View {
        let what = Capturing.reader.read(text, link: link, now: now, calendar: Place.calendar, projects: agenda.projects), card = agenda.preview(what, now: now, Place.calendar)
        let already = what.title.isEmpty ? [] : agenda.similar(to: what.title, link: link?.url, now: now)
        NavigationStack {
            Form {
                Section {
                    CaptureField(text: $text, parts: what.parts, color: UIColor(tint(card)), size: min(size, 40)) { keep() }
                        .overlay(alignment: .topLeading) { if text.isEmpty { Text("Apunta lo que sea").font(.system(size: min(size, 40), weight: .semibold)).foregroundStyle(.tertiary).allowsHitTesting(false).accessibilityHidden(true) } }
                    if let link { chip(link) }
                }
                if text.isEmpty && link == nil {
                    Section("Por ejemplo") {
                        ForEach(["Llamar a Marta mañana a las 10", "Enviar la factura el viernes", "Cumpleaños de Luis el 14 de marzo"], id: \.self) { example in Button(example) { text = example }.foregroundStyle(.secondary).accessibilityHint("Escribe este ejemplo") }
                    }
                } else {
                    Section {
                        Label { VStack(alignment: .leading, spacing: 2) { Text(card.title); Text(card.detail).font(.subheadline).foregroundStyle(.secondary) } } icon: { Image(systemName: symbol(card)).foregroundStyle(tint(card)) }
                            .labelStyle(RowLabel()).contentTransition(.opacity).animation(Move.quick, value: card.tint).accessibilityElement(children: .combine).accessibilityAddTraits(.updatesFrequently).accessibilityIdentifier("destino")
                    } footer: { if !already.isEmpty { Text("Ya lo tenías: \(already.joined(separator: ", "))") } }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { if text.isEmpty { cancel() } else { leaving = true } }.confirmationDialog("¿Descartar lo escrito?", isPresented: $leaving) { discard }.accessibilityIdentifier("cancelar") }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar", systemImage: "checkmark") { keep() }.disabled(what.target == .nothing).accessibilityIdentifier("guardar") }
            }
        }
        .dismissalConfirmationDialog("¿Descartar lo escrito?", shouldPresent: !text.isEmpty) { discard }
        // Whole from the start: half open, the keyboard pushed it up a moment later and what is in it was cut on the way.
        .presentationDetents([.large])
        .onAppear { if let waiting { text = waiting } }
        .onChange(of: text) { wait(text) }
    }
    private var discard: some View { Button("Descartar", role: .destructive) { Self.forget(draft, about); cancel() } }
    /// What is shared is forgotten once it is saved: if it cannot be, it still waits.
    private func keep() { if about == nil { Self.forget(draft, nil) }; save(text) }
    private var waiting: String? {
        guard let about else { return draft?.string(forKey: Self.key) }
        return draft?.dictionary(forKey: Self.shared)?[about] as? String
    }
    private func wait(_ text: String) {
        guard !text.isEmpty else { return Self.forget(draft, about) }
        guard let about else { draft?.set(text, forKey: Self.key); return }
        var all = draft?.dictionary(forKey: Self.shared) ?? [:]; all[about] = text; draft?.set(all, forKey: Self.shared)
    }
    static func forget(_ draft: UserDefaults?, _ about: String?) {
        guard let about else { draft?.removeObject(forKey: key); return }
        var all = draft?.dictionary(forKey: shared) ?? [:]; all[about] = nil; draft?.set(all.isEmpty ? nil : all, forKey: shared)
    }
    private func chip(_ page: SharedLink) -> some View {
        HStack {
            Label(page.title, systemImage: "link").font(.subheadline).lineLimit(1)
            Spacer()
            Button("Quitar el enlace", systemImage: "xmark.circle.fill") { withAnimation(Move.quick) { link = nil } }.labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary).accessibilityIdentifier("quitar-enlace")
        }.accessibilityElement(children: .contain).accessibilityLabel("Enlace, \(page.title)")
    }
    private func symbol(_ card: CapturePreview) -> String {
        switch card.tint { case .empty, .list: "checklist"; case .dated: "calendar"; case .remember: "bell"; case .hour: "calendar.day.timeline.left" }
    }
    /// At night the hour is too dark for a word on black.
    private func tint(_ card: CapturePreview) -> Color {
        switch card.tint { case .empty, .list: .secondary; case .dated, .remember: .orange; case .hour(let h): .hour(max(8, min(20, h))) }
    }
}

/// A native text view, first responder before its first frame, that colours words without touching the cursor.
struct CaptureField: UIViewRepresentable {
    @Binding var text: String
    var parts: [NSRange], color: UIColor, size: CGFloat
    /// Return begins another line, and only on an empty one it is over.
    var many = false
    /// The keyboard is asked for once the sheet is on its way: loading it, the first time, stops the app for a moment, and the sheet with it.
    var waits = false
    /// Rubbing out with nothing left: the line before comes back.
    var back: () -> Void = {}
    var send: () -> Void

    final class Field: UITextView {
        var back: () -> Void = {}, waits = false
        override func deleteBackward() { let empty = text.isEmpty; super.deleteBackward(); if empty { back() } }
        override func didMoveToWindow() {
            super.didMoveToWindow(); guard window != nil else { return }
            if waits { FirstFrame.after { [weak self] in _ = self?.becomeFirstResponder() } } else { becomeFirstResponder() }
        }
    }
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CaptureField
        init(_ parent: CaptureField) { self.parent = parent }
        func textViewDidChange(_ view: UITextView) { parent.text = view.text }
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "\n" { parent.send(); return false }; return true
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> Field {
        let view = Field(usingTextLayoutManager: true); view.waits = waits
        view.backgroundColor = .clear; view.textContainerInset = .zero; view.textContainer.lineFragmentPadding = 0; view.isScrollEnabled = false
        view.tintColor = .white; view.returnKeyType = many ? .default : .done; view.keyboardAppearance = .dark; view.autocapitalizationType = .sentences; view.delegate = context.coordinator
        view.accessibilityLabel = "Apunta lo que sea"; view.accessibilityIdentifier = "campo"
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }
    func updateUIView(_ view: Field, context: Context) {
        context.coordinator.parent = self; view.back = back
        let line = NSMutableParagraphStyle(), height = size * (many ? 1.18 : 1.25); line.minimumLineHeight = height; line.maximumLineHeight = height
        var base: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size, weight: many ? .bold : .semibold), .foregroundColor: UIColor.label, .paragraphStyle: line]
        if many { base[.kern] = -0.022 * size }
        view.typingAttributes = base
        // Dictation and accents in progress are the keyboard's: do not touch them.
        guard view.markedTextRange == nil else { return }
        if view.text != text { view.text = text; view.selectedRange = NSRange(location: (text as NSString).length, length: 0) }
        let all = NSRange(location: 0, length: view.textStorage.length)
        view.textStorage.beginEditing()
        view.textStorage.setAttributes(base, range: all)
        for part in parts where NSMaxRange(part) <= all.length { view.textStorage.addAttribute(.foregroundColor, value: color, range: part) }
        view.textStorage.endEditing()
        view.invalidateIntrinsicContentSize()
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Field, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }
}

/// Once a frame with what there is now has gone to the screen: the second tick, for the first may come before it is committed.
@MainActor private final class FirstFrame: NSObject {
    private var ticks = 0, link: CADisplayLink?, work: (() -> Void)?
    static func after(_ work: @escaping () -> Void) {
        let one = FirstFrame(); one.work = work
        one.link = CADisplayLink(target: one, selector: #selector(tick)); one.link?.add(to: .main, forMode: .common)
    }
    @objc private func tick() { ticks += 1; guard ticks > 1 else { return }; link?.invalidate(); link = nil; work?(); work = nil }
}

import ActivityKit
import AVFoundation
import PhoneCore
import Speech
import SwiftUI

/// Listens and writes down. Words are turned into text on this phone; what is heard is not kept nor sent anywhere.
@MainActor final class Dictation {
    static let shared = Dictation()
    private var session: CaptureSession?, ending = false
    var listening: Bool { session != nil }

    static func allowed(ask: Bool) async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: true
        case .undetermined where ask: await AVAudioApplication.requestRecordPermission()
        default: false
        }
    }
    func run() async {
        // Pressed while it listens: that is all.
        guard session == nil else { ending = true; return }
        session = CaptureSession(); ending = false; defer { session = nil }
        guard await Self.allowed(ask: false) else { return await JottedActivity.tell("Deja usar el micrófono en Ajustes") }
        // Said another time and never kept: it goes first, or this one would be written over it.
        if let left = Place.shared?.data(forKey: Self.journal).flatMap({ try? JSONDecoder().decode(CaptureSession.self, from: $0) }), !left.isEmpty, (try? Self.keep(left.text)) == nil { return await JottedActivity.tell(Self.notKept) }
        JottedActivity.listen(done: [], now: "", tone: nil, level: [])
        do {
            let text = try await listen()
            guard !text.isEmpty else { Self.forget(); return await JottedActivity.tell("No he oído nada") }
            try await write(text)
        } catch {
            // What was understood until then is not lost for it.
            if let text = session?.text, !text.isEmpty { if (try? await write(text)) == nil { await JottedActivity.tell(Self.notKept) }; return }
            await JottedActivity.tell(error is NoVoice ? "La primera vez hace falta conexión" : "No he podido escuchar. Prueba otra vez")
        }
    }
    private static let notKept = "No se ha podido guardar. Lo dicho está aquí: abre la app"
    /// In the journal until it is in the list: whatever fails, it is one of the two.
    private static func keep(_ text: String) throws -> (session: CaptureSession, before: Agenda, after: Agenda) {
        var session = CaptureSession(text), before = Agenda()
        if let data = try? JSONEncoder().encode(session) { Place.shared?.set(data, forKey: journal) }
        let after = try Place.store.update { a in
            a.settle(now: Place.now, Place.calendar); before = a
            session.write(to: &a, finished: true, with: Capturing.reader, now: Place.now, Place.calendar)
        }
        forget(); return (session, before, after)
    }
    private func write(_ text: String) async throws {
        let (session, before, after) = try Self.keep(text)
        self.session?.text = text
        Place.shared?.set(try? JSONEncoder().encode(JottedUndo(session.made.map(\.id), before: before, after: after)), forKey: JottedActivity.key)
        Haptic.close(); await JottedActivity.said(session.made.compactMap { after.jotted($0.id, now: Place.now, Place.calendar) })
        Place.changed(); Place.deliver(); await Notices.shared.schedule()
    }
    /// Killed in the middle, the next time it is opened it is there. Apart from what is typed: something half written in + is not touched.
    static let journal = "dictando"
    private static func forget() { Place.shared?.removeObject(forKey: journal) }

    private struct NoVoice: Error {}
    /// Spanish on this phone: brought by iOS the first time, and from then on it needs no network.
    private static func ear() async throws -> SpeechTranscriber {
        guard SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "es-ES")) else { throw NoVoice() }
        let ear = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        if await AssetInventory.status(forModules: [ear]) != .installed {
            do { try await AssetInventory.assetInstallationRequest(supporting: [ear])?.downloadAndInstall() } catch { throw NoVoice() }
        }
        return ear
    }
    /// Beforehand, with the app open, so that the first time does not wait for it.
    static func prepare() { guard AVAudioApplication.shared.recordPermission == .granted else { return }; Task(priority: .utility) { _ = try? await ear() } }

    private func listen() async throws -> String {
        let ear = try await Self.ear(), analyzer = SpeechAnalyzer(modules: [ear]), audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .default, options: [.duckOthers]); try audio.setActive(true)
        defer { try? audio.setActive(false, options: .notifyOthersOnDeactivation) }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [ear]) else { throw NoVoice() }
        let engine = AVAudioEngine(), own = engine.inputNode.outputFormat(forBus: 0), meter = Meter()
        guard own.sampleRate > 0, let turn = AVAudioConverter(from: own, to: format) else { throw NoVoice() }
        let (sound, feed) = AsyncStream<AnalyzerInput>.makeStream()
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: own) { buffer, _ in
            meter.hear(buffer)
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / own.sampleRate) + 64) else { return }
            var given = false
            turn.convert(to: out, error: nil) { _, status in status.pointee = given ? .noDataNow : .haveData; given = true; return buffer }
            if out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
        }
        defer { engine.inputNode.removeTap(onBus: 0); engine.stop() }
        engine.prepare(); try engine.start(); Haptic.pick()
        let heard = Heard(), reading = Task { @MainActor in
            for try await result in ear.results { heard.take(String(result.text.characters), final: result.isFinal); self.show(heard.text, meter.levels) }
        }
        try await analyzer.start(inputSequence: sound)
        var wait = Listening(now: .now)
        while !ending {
            try await Task.sleep(for: .milliseconds(100))
            if wait.hear(heard.text, level: meter.level, now: .now) != .going { break }
        }
        engine.stop(); feed.finish(); try await analyzer.finalizeAndFinishThroughEndOfInput(); try await reading.value
        return Spoken.written(heard.text)
    }
    private func show(_ said: String, _ level: [Double]) {
        let text = Spoken.written(said); guard var now = session, text != now.text else { return }
        now.text = text; session = now
        if let data = try? JSONEncoder().encode(now) { Place.shared?.set(data, forKey: Self.journal) }
        // Each thing goes down to its line as it is said; the last one is still being said.
        guard let agenda = try? Place.store.read() else { return }
        let lines = CaptureLines.split(text), seen = CaptureSession(lines.dropLast().map { $0 + "\n" }.joined() + (lines.last ?? "")), last = seen.preview(over: agenda, with: Capturing.reader, now: Place.now, Place.calendar).first?.jotted
        JottedActivity.listen(done: Array(lines.dropLast()), now: lines.last ?? "", tone: last.flatMap { $0.place.isEmpty ? nil : $0 }, level: level)
    }
    /// What is final stays; what comes after it is still changing.
    @MainActor private final class Heard {
        private var sure = "", maybe = ""
        var text: String { (sure + maybe).trimmingCharacters(in: .whitespaces) }
        func take(_ words: String, final: Bool) { if final { sure += words; maybe = "" } else { maybe = words } }
    }
}
/// How loud it is, from the thread of the sound.
private final class Meter: @unchecked Sendable {
    private let lock = NSLock(); private var last = [Double](repeating: 0, count: 22)
    var level: Double { lock.withLock { last.last ?? 0 } }
    var levels: [Double] { lock.withLock { last } }
    func hear(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        var sum: Float = 0; for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
        let loud = min(1, Double((sum / Float(buffer.frameLength)).squareRoot()) * 6)
        lock.withLock { last.removeFirst(); last.append(loud) }
    }
}

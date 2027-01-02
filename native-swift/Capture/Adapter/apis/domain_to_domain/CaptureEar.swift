import AVFoundation
import Speech

/// Listens, and gives the words as they are said. They are turned into text on this Mac: what is heard is not kept nor sent anywhere.
@MainActor public final class CaptureEar {
    public enum Trouble: Error { case notAllowed, noVoice }
    private var engine: AVAudioEngine?, stopping = false
    public init() {}
    public var listening: Bool { engine != nil }
    /// It is over: what was being said is still written.
    public func stop() { stopping = true }

    /// Until `stop`, or some seconds quiet. `heard` gets all that has been said each time.
    public func listen(_ heard: @escaping @MainActor (String) -> Void) async throws {
        guard engine == nil else { return }
        stopping = false
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Trouble.notAllowed }
        guard SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "es-ES")) else { throw Trouble.noVoice }
        let ear = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        // Brought by macOS the first time; from then on it needs no network.
        if await AssetInventory.status(forModules: [ear]) != .installed {
            do { try await AssetInventory.assetInstallationRequest(supporting: [ear])?.downloadAndInstall() } catch { throw Trouble.noVoice }
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [ear]) else { throw Trouble.noVoice }
        let engine = AVAudioEngine(), own = engine.inputNode.outputFormat(forBus: 0)
        guard own.sampleRate > 0, let turn = AVAudioConverter(from: own, to: format) else { throw Trouble.noVoice }
        let analyzer = SpeechAnalyzer(modules: [ear]), (sound, feed) = AsyncStream<AnalyzerInput>.makeStream()
        engine.inputNode.installTap(onBus: 0, bufferSize: 2048, format: own, block: Self.pour(turn, from: own, to: format, feed))
        self.engine = engine
        defer { engine.inputNode.removeTap(onBus: 0); engine.stop(); self.engine = nil }
        engine.prepare(); try engine.start()
        var sure = "", maybe = "", last = Date(), began = Date()
        let reading = Task { @MainActor in
            for try await result in ear.results {
                let words = String(result.text.characters)
                if result.isFinal { sure += words; maybe = "" } else { maybe = words }
                last = Date(); heard((sure + maybe).trimmingCharacters(in: .whitespaces))
            }
        }
        try await analyzer.start(inputSequence: sound)
        began = Date()
        while !stopping {
            try await Task.sleep(for: .milliseconds(100))
            // Nothing to press: some seconds without another word, and it is over.
            if (sure + maybe).isEmpty ? Date().timeIntervalSince(began) > 8 : Date().timeIntervalSince(last) > 3 { break }
        }
        engine.stop(); feed.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput(); try await reading.value
    }
    /// On the thread of the sound.
    private nonisolated static func pour(_ turn: AVAudioConverter, from own: AVAudioFormat, to format: AVAudioFormat, _ feed: AsyncStream<AnalyzerInput>.Continuation) -> AVAudioNodeTapBlock {
        { buffer, _ in
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / own.sampleRate) + 64) else { return }
            var given = false
            turn.convert(to: out, error: nil) { _, status in status.pointee = given ? .noDataNow : .haveData; given = true; return buffer }
            if out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
        }
    }
}

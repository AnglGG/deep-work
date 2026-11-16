import AppKit
import AppShell

/// «Lo que suena» in any app, through the vendored mediaremote-adapter (BSD-3, ungive): one `perl … stream` process that
/// macOS wakes only when the player changes (no polling), plus a short-lived `perl … send N` per button.
/// JSON lines are parsed off the main thread; the artwork is decoded once per track, scaled to 216 px and its average
/// color computed there. `changed` runs on the main thread.
final class NowPlayingAdapter {
    let script: URL, framework: URL
    var changed: (ShellNowPlaying?) -> Void = { _ in }
    private let queue = DispatchQueue(label: "deep-work.now-playing", qos: .utility)
    private var process: Process?
    private var stream = NowPlayingStream()
    private var buffer = Data()
    private var artwork: (image: NSImage, tint: NSColor?)?
    private var restarts: [Date] = []
    private var stopped = true
    private(set) var current: ShellNowPlaying?

    /// Nil when the app bundle lacks the adapter (fixtures, a partial build).
    init?(resources: URL) {
        let folder = resources.appendingPathComponent("MediaRemoteAdapter", isDirectory: true)
        script = folder.appendingPathComponent("mediaremote-adapter.pl")
        framework = folder.appendingPathComponent("MediaRemoteAdapter.framework", isDirectory: true)
        guard FileManager.default.fileExists(atPath: script.path), FileManager.default.fileExists(atPath: framework.path) else { return nil }
    }

    func start() { queue.async { self.stopped = false; self.launch() } }
    func stop() {
        queue.sync {
            stopped = true
            process?.standardOutput.flatMap { $0 as? Pipe }?.fileHandleForReading.readabilityHandler = nil
            if process?.isRunning == true { process?.terminate() }
            process = nil
        }
    }

    /// Play/pause, next, previous. The playing flag flips at once; the stream confirms it.
    func send(_ command: ShellMediaCommand) {
        let id = switch command { case .toggle: 2; case .next: 4; case .previous: 5 }
        if command == .toggle, var now = current {
            let elapsed = now.elapsed(at: Date())
            now.playing.toggle(); now.elapsed = elapsed; now.timestamp = Date()
            current = now; changed(now)
        }
        queue.async {
            let send = Process()
            send.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            send.arguments = [self.script.path, self.framework.path, "send", String(id)]
            send.standardOutput = FileHandle.nullDevice; send.standardError = FileHandle.nullDevice
            try? send.run()
        }
    }

    private func launch() {
        guard !stopped, process == nil else { return }
        // A crashing adapter is restarted at most 3 times in 10 minutes, then left off until the next launch.
        restarts = restarts.filter { $0.timeIntervalSinceNow > -600 }
        guard restarts.count < 3 else { return }
        restarts.append(Date())
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, framework.path, "stream", "--debounce=150"]
        process.standardOutput = output; process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            self?.queue.async { self?.receive(data) }
        }
        process.terminationHandler = { [weak self] _ in
            self?.queue.asyncAfter(deadline: .now() + 2) {
                guard let self, !self.stopped else { return }
                self.process = nil; self.buffer.removeAll(); self.launch()
            }
        }
        do { try process.run(); self.process = process } catch { output.fileHandleForReading.readabilityHandler = nil }
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else { return }
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            buffer.removeSubrange(buffer.startIndex...end)
            guard let update = stream.apply(line) else { continue }
            if update.artworkChanged { artwork = update.artwork.flatMap(Self.thumbnail) }
            let value = stream.nowPlaying(app: Self.appName(stream.bundleID), artwork: artwork?.image, tint: artwork?.tint)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.current != value || self.current?.tint != value?.tint else { return }
                self.current = value; self.changed(value)
            }
        }
        // A runaway line (never ends) is dropped instead of growing without bound.
        if buffer.count > 8_000_000 { buffer.removeAll() }
    }

    /// The artwork scaled to 216 px (enough for the 108 pt cover at 2×) and its average color.
    static func thumbnail(_ data: Data) -> (image: NSImage, tint: NSColor?)? {
        guard let source = NSBitmapImageRep(data: data)?.cgImage, source.width > 0, source.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let side = 216, crop = min(source.width, source.height)
        // Square crop of the center, as the cover is drawn.
        guard let square = source.cropping(to: CGRect(x: (source.width - crop) / 2, y: (source.height - crop) / 2, width: crop, height: crop)),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(square, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let scaled = context.makeImage() else { return nil }
        let tint = context.data.map { averageColor($0.assumingMemoryBound(to: UInt8.self), side: side) }
        return (NSImage(cgImage: scaled, size: NSSize(width: side / 2, height: side / 2)), tint)
    }

    /// Mean of every 6th pixel, lifted toward a usable tint (a black cover still gives a dim color, never pure black).
    static func averageColor(_ pixels: UnsafePointer<UInt8>, side: Int) -> NSColor {
        var red = 0.0, green = 0.0, blue = 0.0, count = 0.0
        for y in stride(from: 0, to: side, by: 6) {
            for x in stride(from: 0, to: side, by: 6) {
                let pixel = pixels + (y * side + x) * 4
                red += Double(pixel[0]); green += Double(pixel[1]); blue += Double(pixel[2]); count += 1
            }
        }
        let color = NSColor(srgbRed: red / count / 255, green: green / count / 255, blue: blue / count / 255, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        return NSColor(hue: hue, saturation: min(1, saturation * 1.15), brightness: max(0.35, min(0.8, brightness)), alpha: 1)
    }

    private static var names: [String: String] = [:]
    private static let namesLock = NSLock()
    /// «com.spotify.client» → «Spotify», from the installed app; cached.
    static func appName(_ bundleID: String?) -> String {
        guard let bundleID, !bundleID.isEmpty else { return "" }
        namesLock.lock(); defer { namesLock.unlock() }
        if let name = names[bundleID] { return name }
        let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? ""
        names[bundleID] = name
        return name
    }
}

/// The adapter's stream, one JSON line at a time: `{"type":"data","diff":bool,"payload":{…}}`. A full payload replaces
/// what is known, a diff merges (null removes a key) and an empty full payload means nothing plays. Pure: tested alone.
struct NowPlayingStream {
    private(set) var payload: [String: Any] = [:]
    struct Update { var artworkChanged: Bool; var artwork: Data? }

    /// Nil when the line is not a data update (or not JSON).
    mutating func apply(_ line: Data) -> Update? {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any], object["type"] as? String == "data",
              let values = object["payload"] as? [String: Any] else { return nil }
        let diff = object["diff"] as? Bool ?? false
        let hadArtwork = payload["artworkData"] != nil
        if !diff { payload = [:] }
        for (key, value) in values { if value is NSNull { payload[key] = nil } else { payload[key] = value } }
        let artworkChanged = values["artworkData"] != nil || (!diff && hadArtwork)
        let artwork = artworkChanged ? (payload["artworkData"] as? String).flatMap { Data(base64Encoded: $0) } : nil
        // Keep the decoded bytes only once: the base64 text can weigh hundreds of KB.
        if artworkChanged { payload["artworkData"] = payload["artworkData"] == nil ? nil : true }
        return Update(artworkChanged: artworkChanged, artwork: artwork)
    }
    var bundleID: String? { payload["parentApplicationBundleIdentifier"] as? String ?? payload["bundleIdentifier"] as? String }

    func nowPlaying(app: String, artwork: NSImage?, tint: NSColor?) -> ShellNowPlaying? {
        guard let title = payload["title"] as? String, !title.isEmpty else { return nil }
        let stamp = (payload["timestamp"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) } ?? Date()
        return ShellNowPlaying(title: title, artist: payload["artist"] as? String ?? "", app: app,
            playing: payload["playing"] as? Bool ?? false, duration: (payload["duration"] as? Double).flatMap { $0 > 0 ? $0 : nil },
            elapsed: payload["elapsedTime"] as? Double ?? 0, timestamp: stamp, artwork: artwork, tint: tint)
    }
}

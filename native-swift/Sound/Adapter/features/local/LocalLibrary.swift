import Foundation
import AVFoundation

struct LocalTrack: Codable {
    let id: String
    let file: String
    let title: String
    let artist: String
    let license: String
    let source: String
    let originalName: String?
    var publicValue: AdapterTrack { AdapterTrack(id: id, title: title, artist: artist, license: license) }
}
final class LocalLibrary {
    let directory: URL
    let bundledDirectory: URL?
    var imported: [LocalTrack] = []
    private var bundledLoaded = false
    private var bundledItems: [LocalTrack] = []
    var items: [LocalTrack] {
        ensureBundledLoaded()
        return bundledItems + imported
    }
    var musicDirectory: URL { directory.appendingPathComponent("Music", isDirectory: true) }
    var indexURL: URL { directory.appendingPathComponent("music-index.json") }
    init(directory: URL, bundledDirectory: URL?, deferBundledScan: Bool = false) throws {
        self.directory = directory; self.bundledDirectory = bundledDirectory
        try FileManager.default.createDirectory(at: musicDirectory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: indexURL.path) {
            imported = try JSONDecoder().decode([LocalTrack].self, from: Data(contentsOf: indexURL))
                .filter { $0.file == URL(fileURLWithPath: $0.file).lastPathComponent }
        }
        if !deferBundledScan { ensureBundledLoaded() }
    }
    private func ensureBundledLoaded() {
        guard !bundledLoaded else { return }
        bundledLoaded = true
        guard let bundledDirectory else { return }
        let manifest = bundledDirectory.appendingPathComponent("manifest.json")
        let data = try? Data(contentsOf: manifest)
        let object = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        let metadata = (object as? [[String: Any]]) ?? (object as? [String: Any])?["tracks"] as? [[String: Any]] ?? []
        guard let urls = try? FileManager.default.contentsOfDirectory(at: bundledDirectory, includingPropertiesForKeys: nil) else { return }
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard ["mp3", "m4a", "wav"].contains(url.pathExtension.lowercased()),
                  let probe = try? AVAudioPlayer(contentsOf: url), probe.duration > 0 else { continue }
            let info = metadata.first { $0["file"] as? String == url.lastPathComponent } ?? [:]
            bundledItems.append(LocalTrack(id: "bundled:" + url.lastPathComponent, file: url.lastPathComponent,
                title: info["title"] as? String ?? url.deletingPathExtension().lastPathComponent,
                artist: info["artist"] as? String ?? "", license: info["license"] as? String ?? "",
                source: info["source"] as? String ?? "", originalName: nil))
        }
    }
    func importFiles(_ urls: [URL]) throws -> AdapterImport {
        var additions: [LocalTrack] = [], copied: [URL] = [], rejected: [String] = []
        do {
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    guard ["wav", "mp3", "m4a", "aac", "aif", "aiff", "caf"].contains(url.pathExtension.lowercased()),
                          try AVAudioPlayer(contentsOf: url).duration > 0 else {
                        throw AdapterFailure.unavailable("El archivo no contiene audio compatible.")
                    }
                    let id = UUID().uuidString, file = id + "." + url.pathExtension.lowercased()
                    let destination = musicDirectory.appendingPathComponent(file)
                    try FileManager.default.copyItem(at: url, to: destination)
                    copied.append(destination)
                    additions.append(LocalTrack(id: "local:" + id, file: file,
                        title: url.deletingPathExtension().lastPathComponent, artist: "Biblioteca personal",
                        license: "Archivo local", source: "", originalName: url.lastPathComponent))
                } catch { rejected.append(url.lastPathComponent + ": " + error.localizedDescription) }
            }
            if !additions.isEmpty {
                try JSONEncoder().encode(imported + additions).write(to: indexURL, options: .atomic)
                imported += additions
            }
            return AdapterImport(imported: additions.map(\.id), rejected: rejected)
        } catch {
            for url in copied { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }
}

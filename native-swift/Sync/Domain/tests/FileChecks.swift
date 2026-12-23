import Foundation
@testable import SyncDomain

/// The other process: a phone that writes down tasks through a folder until it is killed or done.
@MainActor func folderPhone(_ shelf: String, _ own: String) async {
    guard let transport = try? FolderSyncTransport(URL(fileURLWithPath: shelf)), let phone = try? SyncClient(transport: transport, folder: URL(fileURLWithPath: own)) else { exit(3) }
    let first = phone.queueNext
    for n in first..<max(first, 61) {
        guard (try? phone.perform([.createTask(id: "f\(n)", title: "Desde fuera \(n)", due: nil)])) != nil else { exit(4) }
        // Said only once it is on disk: what the test counts as written.
        print("f\(n)"); fflush(stdout)
        if n % 5 == 0 { await phone.sync() }
    }
    let end = Date().addingTimeInterval(20)
    while !phone.pending.isEmpty, Date() < end { await phone.sync(); try? await Task.sleep(nanoseconds: 5_000_000) }
    exit(phone.pending.isEmpty ? 0 : 5)
}

@MainActor func fileChecks(_ checks: Checks, _ root: URL) async throws {
    let folder = root.appendingPathComponent("folder-\(UUID().uuidString)"), file = SyncFile(folder.appendingPathComponent("a.json"))
    try checks.check("no file is not an error", try file.load() == nil)
    try file.save(Data("uno".utf8)); try file.save(Data("dos".utf8))
    let mode = try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int
    try checks.check("replaced whole, private and out of backups", try file.load() == Data("dos".utf8) && mode == 0o600 && file.url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    try Data("a med".utf8).write(to: folder.appendingPathComponent(".a.json.new"))
    try checks.check("a write cut half-way leaves the old one", try file.load() == Data("dos".utf8))

    let shelf = folder.appendingPathComponent("shelf"), own = folder.appendingPathComponent("phone"), world = World()
    let desk = try SyncDesk(transports: ["local": FolderSyncTransport(shelf)], store: SyncFile(folder.appendingPathComponent("log.json")), host: world)
    var said = Set<String>(), kills = 0, status: Int32 = -1
    for attempt in 0..<12 {
        let child = Process(), pipe = Pipe()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]); child.arguments = ["--phone", shelf.path, own.path]; child.standardOutput = pipe
        try child.run()
        // Killed without warning a few times, then let to finish.
        if attempt < 8 { try await Task.sleep(nanoseconds: UInt64(20 + attempt * 7) * 1_000_000); await desk.sync(); if child.isRunning { kill(child.processIdentifier, SIGKILL); kills += 1 } }
        while child.isRunning { await desk.sync(); try await Task.sleep(nanoseconds: 3_000_000) }
        String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").forEach { said.insert(String($0)) }
        status = child.terminationStatus
        if child.terminationReason == .exit { break }
    }
    await desk.sync()
    try checks.check("two processes through a folder, one killed several times: each task once", status == 0 && kills > 0 && said.count > 0 && said.allSatisfy { world.tasks[$0] != nil } && world.created.values.allSatisfy { $0 == 1 } && world.created.count == 60)
}

@MainActor func sizeChecks(_ checks: Checks, _ root: URL) async throws -> [String: Double] {
    let world = World(), words = ["Preparar", "la", "presentación", "de", "Budky", "para", "el", "jueves", "con", "los", "datos", "nuevos"]
    func title(_ n: Int) -> String { (0..<(4 + n % 6)).map { words[(n * 7 + $0 * 5) % words.count] }.joined(separator: " ") }
    // 250 open tasks (half with a date), 14 days with 9 things each, 12 reminders, 15 done today.
    for n in 0..<250 { let id = UUID().uuidString; world.tasks[id] = SyncTask(id: id, title: title(n), project: "Universidad", due: n % 2 == 0 ? SyncDue(day: "2026-12-2\(n % 9)") : nil, priority: n % 4 + 1) }
    let ids = world.tasks.keys.sorted()
    for n in 0..<126 { let id = "de" + UUID().uuidString.lowercased().prefix(24), start = Double(n / 9 * 24 + 8 + n % 9); world.blocks[id] = SyncBlock(id: id, title: title(n), project: "CutMax", span: span(start, start + 1), own: n % 3 != 0, worked: 3600, tasks: n % 3 == 1 ? ids.dropFirst(n).prefix(2).map { SyncBlockTask(id: $0, title: title(n + 1)) } : []) }
    for n in 0..<12 { world.reminders["r\(n)"] = SyncReminder(id: "r\(n)", title: "Cumpleaños de \(n)", due: SyncDue(day: "2027-01-0\(n % 9 + 1)"), yearly: true) }
    for n in 0..<15 { world.done["d\(n)"] = SyncDone(id: UUID().uuidString, title: title(n), project: "Personal", at: at(9)) }
    let shelf = MemorySyncTransport(), folder = root.appendingPathComponent("size-\(UUID().uuidString)")
    let phone = try SyncClient(transport: shelf, folder: folder.appendingPathComponent("phone")), desk = try SyncDesk(transports: ["icloud": shelf], store: SyncFile(folder.appendingPathComponent("log.json")), host: world)
    await desk.sync(); await phone.sync()
    let bytes = try await shelf.photo()!.count
    func ms(_ work: () async throws -> Void) async rethrows -> Double { let start = DispatchTime.now().uptimeNanoseconds; try await work(); return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6 }
    // A month of use already in the log.
    for n in 0..<1500 { if n % 100 == 0 { advanced("un mes de uso, \(n)"); await phone.sync(); await desk.sync(); await phone.sync() }; try phone.perform([.createTask(id: "m\(n)", title: "x", due: nil)]) }
    advanced("el mes, a su sitio"); await phone.sync(); await desk.sync(); await phone.sync(); await desk.sync()
    advanced("el mes, fuera")
    for n in 0..<1500 { world.tasks["m\(n)"] = nil }
    await desk.sync(); await phone.sync()
    var tap: [Double] = [], apply: [Double] = []
    for n in 0..<40 { advanced("gesto \(n)")
        tap.append(try await ms { try phone.perform([.createTask(id: "z\(n)", title: "Una más", due: nil)]) })
        await phone.sync(); apply.append(await ms { await desk.sync() }); await phone.sync()
    }
    tap.sort(); apply.sort()
    let log = try Data(contentsOf: folder.appendingPathComponent("log.json")).count
    let result = ["photoBytes": Double(bytes), "gestureMsMedian": tap[20], "gestureMsWorst": tap[39], "deskPassMsMedian": apply[20], "deskPassMsWorst": apply[39], "logBytesAfterAMonth": Double(log)]
    print("measures", result)
    try checks.check("the photo of a real-sized fortnight is far from CloudKit's 1 MB", bytes < 200_000 && bytes > 40_000)
    try checks.check("a gesture is on disk and drawn within a frame or two", inTime(tap[20], under: 33))
    try checks.check("the Mac applies an order and publishes in under 100 ms", inTime(apply[20], under: 100))
    return result
}

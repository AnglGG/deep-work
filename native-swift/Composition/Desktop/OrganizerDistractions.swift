import AppKit
import ActivityDomain
import AppShell
import Sessions

/// Distraction during deep work (docs/ORGANIZER-FEATURES.md «Distracciones»), as Rize does it: during a deep session, once the use of
/// distraction apps (Mac or iPhone) since the start or the last alert reaches 90 s, the notch says «TikTok · 2 min»
/// for a while with «Permitir aquí» (the app stops counting in this block). When the session ends, the notch gives
/// the summary («25 de 60 min en TikTok/Instagram»). Shallow sessions are never watched. Nothing takes focus.
///
/// iPhone use reaches the Mac only when Screen Time syncs it (minutes late, see RESULTS): the alert then says
/// «hace 12 min», and the calendar keeps the final figures once they arrive.
@MainActor final class OrganizerDistractionWatch {
    struct Watched: Equatable {
        var sessionID: String
        /// Where «Permitir aquí» is kept: the block's event id, or the session id without a block.
        var key: String
        /// Worked segments up to the last alert or answer do not count again.
        var acknowledged: Date
        var deep: Bool
    }
    static let tick: TimeInterval = 15, iPhoneEvery: TimeInterval = 60
    static let alertVisible: TimeInterval = 45, summaryVisible: TimeInterval = 90

    var watched: Watched?
    /// The text of the notch notice this watch put there (nil: none of ours is up), and when it goes away.
    var notice: String?
    var noticeUntil: Date?
    var iPhone: [UsageInterval] = []
    var iPhoneRead: Date?
    var evaluating = false
    var timer: Timer?
    /// Test hook: called after each evaluation ends.
    var evaluated: () -> Void = {}
}

extension DesktopOrganizer {
    /// Called on every session change and by the watch's own timer.
    func watchDistractions() {
        let watch = distractionWatch, now = now()
        if let until = watch.noticeUntil, now >= until { hideDistractionNotice() }
        let active = runtime.sessions.snapshot().active
        let open = active.map { ["running", "paused"].contains($0.phase) } ?? false
        if let active, open {
            if watch.watched?.sessionID != active.id {
                if watch.watched != nil { finishWatch(now: now) }
                // Just started, the session has no length yet: one second ahead only gives it a block and a start.
                guard let session = plannerSession(active, now: now.addingTimeInterval(1)) else { return }
                watch.watched = Watched(sessionID: active.id, key: session.blockID ?? active.id, acknowledged: session.start,
                                        deep: active.kind == "deep")
            }
            guard watch.watched?.deep == true else { return }
            startWatchTimer()
            if active.phase == "running" { evaluateDistraction(now: now) }
        } else if watch.watched != nil {
            finishWatch(now: now)
        } else if watch.notice == nil {
            watch.timer?.invalidate(); watch.timer = nil
        }
    }

    typealias Watched = OrganizerDistractionWatch.Watched

    /// The session as the planner sees it (its block id and worked segments).
    func plannerSession(_ record: SessionRecord, now: Date) -> OrganizerPlan.Session? {
        var single = OrganizerReading(); single.records = [record]
        let keys = Dictionary(reading.events.map { ($0.planKey, $0.eventID) }, uniquingKeysWith: { a, _ in a })
        return OrganizerPlan.sessions(single, now: now, blockIDs: keys).first
    }

    func startWatchTimer() {
        guard distractionWatch.timer == nil else { return }
        let timer = Timer(timeInterval: OrganizerDistractionWatch.tick, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchDistractions() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common); distractionWatch.timer = timer
    }

    /// Reads Mac usage (and the iPhone at most once a minute) off the main thread, then alerts if due.
    func evaluateDistraction(now: Date) {
        let watch = distractionWatch
        guard !watch.evaluating, let watched = watch.watched, watch.notice == nil,
              let active = runtime.sessions.snapshot().active, active.id == watched.sessionID,
              let session = plannerSession(active, now: now) else { return }
        let spans = session.worked.compactMap { $0.intersection(with: DateInterval(start: max($0.start, watched.acknowledged), end: max(watched.acknowledged, $0.end))) }
            .filter { $0.duration > 0 }
        guard spans.reduce(0, { $0 + $1.duration }) >= DistractionAlert.threshold else { return }
        let mac = services.macUsage, phone = services.iPhoneUsage, start = session.start
        let readPhone = watch.iPhoneRead.map { now.timeIntervalSince($0) >= OrganizerDistractionWatch.iPhoneEvery } ?? true
        let list = state.distractions ?? .standard, allowed = Set(state.distractionAllowed[watched.key] ?? [])
        watch.evaluating = true
        Task { [weak self] in
            let (macIntervals, phoneIntervals) = await Task.detached { () -> ([UsageInterval], [UsageInterval]?) in
                let macIntervals = mac(start, now)
                guard readPhone else { return (macIntervals, nil) }
                if case let .success(values) = phone(start) { return (macIntervals, values) }
                return (macIntervals, [])
            }.value
            guard let self else { return }
            let watch = self.distractionWatch
            watch.evaluating = false
            if let phoneIntervals { watch.iPhone = phoneIntervals; watch.iPhoneRead = now }
            defer { watch.evaluated() }
            guard watch.watched == watched, watch.notice == nil,
                  let alert = DistractionAlert.due(spans: spans, now: now, intervals: macIntervals + watch.iPhone, list: list, allowed: allowed)
            else { return }
            watch.watched?.acknowledged = now
            self.showDistractionNotice(alert.text(now: now), fold: "Permitir aquí", overSession: true,
                visible: OrganizerDistractionWatch.alertVisible, now: now,
                onFold: { [weak self] in self?.allowDistraction(key: watched.key, bundleIDs: alert.bundleIDs) })
        }
    }

    /// The deep session ended: the summary of its worked time, from what has reached the Mac so far.
    func finishWatch(now: Date) {
        let watch = distractionWatch
        guard let watched = watch.watched else { return }
        watch.watched = nil
        if watch.notice != nil { hideDistractionNotice() }
        // The summary's own notice restarts it to hide itself.
        watch.timer?.invalidate(); watch.timer = nil
        guard watched.deep,
              let record = runtime.sessions.records().first(where: { $0.id == watched.sessionID })
                ?? runtime.sessions.snapshot().active.flatMap({ $0.id == watched.sessionID ? $0 : nil }),
              let session = plannerSession(record, now: now), !session.worked.isEmpty else { return }
        let mac = services.macUsage, phone = services.iPhoneUsage, start = session.start, end = session.end
        let list = state.distractions ?? .standard, allowed = Set(state.distractionAllowed[watched.key] ?? [])
        Task { [weak self] in
            let intervals = await Task.detached { () -> [UsageInterval] in
                var values = mac(start, end)
                if case let .success(phoneValues) = phone(start) { values += phoneValues }
                return values
            }.value
            guard let self else { return }
            // A new session or its alert came first: the old summary is not shown over it.
            guard self.distractionWatch.watched == nil, self.distractionWatch.notice == nil else { self.distractionWatch.evaluated(); return }
            let report = DistractionReport(spans: session.worked, intervals: intervals, list: list, allowed: allowed)
            let minutes = Int((report.total / 60).rounded())
            guard minutes >= 1 else { self.distractionWatch.evaluated(); return }
            let text = report.summary ?? "Sin distracciones · \(minutes) min"
            self.showDistractionNotice(text, fold: "Vale", overSession: false, visible: OrganizerDistractionWatch.summaryVisible,
                now: self.now(), onOpen: { [weak self] in self?.showWindow() }, onFold: {})
            self.render()
            self.distractionWatch.evaluated()
        }
    }

    /// Shows our notice unless another host notice (close the day) is up; it hides itself after `visible`.
    func showDistractionNotice(_ text: String, fold: String, overSession: Bool, visible: TimeInterval, now: Date,
                               onOpen: (() -> Void)? = nil, onFold: @escaping () -> Void) {
        guard let shell, shell.notchNotice == nil || distractionWatch.notice != nil else { return }
        distractionWatch.notice = text; distractionWatch.noticeUntil = now.addingTimeInterval(visible)
        shell.showNotchNotice(ShellNotchNotice(text: text, fold: fold, overSession: overSession,
            onOpen: { [weak self] in self?.hideDistractionNotice(); onOpen?() },
            onFold: { [weak self] in self?.hideDistractionNotice(); onFold() }))
        startWatchTimer()
    }

    func hideDistractionNotice() {
        let watch = distractionWatch
        guard let text = watch.notice else { return }
        watch.notice = nil; watch.noticeUntil = nil
        if shell?.notchNotice?.text == text { shell?.showNotchNotice(nil) }
        // A close-the-day notice that waited behind ours comes back now.
        presentCloseDay()
    }

    /// «Permitir aquí»: the app stops being a distraction in this block (or block-less session), now and in the
    /// calendar. Kept in the organizer state.
    func allowDistraction(key: String, bundleIDs: [String]) {
        guard !bundleIDs.isEmpty else { return }
        var allowed = state.distractionAllowed[key] ?? []
        for id in bundleIDs where !allowed.contains(id) { allowed.append(id) }
        state.distractionAllowed[key] = allowed
        saveState(); render()
    }

    /// «Permitir aquí» on the card: the app named in «Lo hecho» of a block or session item.
    func allowDistraction(itemID: String, name: String) {
        let key = itemID.hasPrefix("session:") ? String(itemID.dropFirst("session:".count)) : itemID
        let list = state.distractions ?? .standard
        var ids = list.apps.first { $0.name == name }?.bundleIDs ?? []
        ids += usage.filter { UsageNames.name(bundleID: $0.bundleID, appName: $0.appName, list: list) == name }.map(\.bundleID)
        allowDistraction(key: key, bundleIDs: Array(Set(ids)).sorted())
    }

    /// Ajustes › Distracciones: the edited list (the standard one is kept as nil, so it follows later releases).
    func setDistractions(_ text: String) -> String {
        switch DistractionList.parse(text) {
        case let .failure(error): return error.message
        case let .success(list):
            state.distractions = list == .standard ? nil : list
            saveState(); render()
            return list.apps.isEmpty ? "Sin distracciones: no habrá avisos." : "Distracciones: " + list.text + "."
        }
    }

    /// Ajustes › Trabajo: what the Day view's activity strip counts as work (standard kept as nil, like distractions).
    func setWork(_ text: String) -> String {
        switch WorkList.parse(text) {
        case let .failure(error): return error.message
        case let .success(list):
            state.work = list == .standard ? nil : list
            saveState(); render()
            return list.apps.isEmpty ? "Sin apps de trabajo: todo saldrá como «otro»." : "Trabajo: " + list.text + "."
        }
    }
}

import Foundation

public struct CalendarEditConflict: Sendable {
    public let message: String, expected: CalendarEvent, fields: CalendarEvent?
    public let deleting: Bool
}
extension Result {
    var failure: Failure? { if case .failure(let error) = self { error } else { nil } }
}
struct CalendarUndo {
    var before: CalendarEvent?, after: CalendarEvent?
    /// A deleted event to create again (a deleted occurrence comes back as a single event).
    var restore: CalendarEvent? = nil
    init(before: CalendarEvent?, after: CalendarEvent?, restore: CalendarEvent? = nil) {
        // The yes was for the change, not for taking it back.
        func quiet(_ event: CalendarEvent?) -> CalendarEvent? { var event = event; event?.tellsGuests = false; return event }
        self.before = quiet(before); self.after = quiet(after); self.restore = quiet(restore)
    }
}
/// Who hears of a change being taken back: an email to each.
public struct CalendarTelling {
    public var title = "", guests = 0
    /// False: that there are some is all that is known.
    public var listed = true
    /// Who is in them now.
    public var who: Set<String> = []
    /// The events it changes, by id.
    public var events: Set<String> = []
    /// Its video call comes back with another link: Google gives no old one again.
    public var newMeet = false
    public init(title: String = "", guests: Int = 0, listed: Bool = true, who: Set<String> = [], events: Set<String> = []) { self.title = title; self.guests = guests; self.listed = listed; self.who = who; self.events = events }
    public init(_ now: CalendarEvent, back: CalendarEvent) {
        self.init(title: now.title, guests: back.guestsTold(over: now), listed: back.guestsListed || now.guestsListed, who: now.others.union(back.others), events: [now.eventID])
        newMeet = back.addMeet && !now.addMeet
    }
}
/// How to take back one change of the calendar, kept by whoever offers its «Deshacer»: the controller only remembers the last.
public struct CalendarUndoTicket {
    let receipt: CalendarUndo?
    /// False when that change has no way back (a series).
    public var isUseful: Bool { receipt != nil }
}
extension CalendarController {
    /// Of the change just made.
    public var undoTicket: CalendarUndoTicket { CalendarUndoTicket(receipt: undoReceipt) }
    /// Takes back that change and no other: only what it touched goes back, over the event as it is now (a note written since
    /// stays). It throws, and nothing is written, if the event is gone or what it touched has changed since.
    /// `refused`: the service said no later. `tellingGuests`: he has seen that it writes to them (`telling(_:)`).
    public func undo(_ ticket: CalendarUndoTicket, tellingGuests: Bool = false, refused: @escaping (Error) -> Void = { _ in }) throws {
        guard var receipt = ticket.receipt else { throw CalendarFailure.invalid("No hay una edición que deshacer.") }
        if let after = receipt.after {
            let now = try asItIs(after, before: receipt.before)
            if let before = receipt.before { receipt.before = try Self.back(before, from: after, over: now) }
            else { try Self.untouched(after, now) }
            receipt.after = now
        }
        receipt.before?.tellsGuests = tellingGuests; receipt.restore?.tellsGuests = tellingGuests
        restoredEventID = nil
        if service.savesInBackground { try applyUndoInBackground(receipt, refused: refused) } else { try applyUndo(receipt) }
        if let old = receipt.restore?.eventID, let new = restoredEventID { broughtBack(old, as: new) }
        undoReceipt = nil; refreshSchedule()
    }
    /// Who would hear if that change were taken back now: over the event as it is, with the link Google gave it and whoever was
    /// invited since. Nobody when it cannot be taken back: `undo` says why.
    public func telling(_ ticket: CalendarUndoTicket) -> CalendarTelling {
        // A deleted event invites its guests again.
        if let back = ticket.receipt?.restore {
            var told = CalendarTelling(title: back.title, guests: back.guestsTold(over: nil), listed: back.guestsListed); told.newMeet = back.addMeet; return told
        }
        guard let before = ticket.receipt?.before, let after = ticket.receipt?.after, let now = try? asItIs(after, before: before),
              let back = try? Self.back(before, from: after, over: now) else { return CalendarTelling() }
        return CalendarTelling(now, back: back)
    }
    /// The id an event reads with now, after being deleted and taken back.
    public func currentID(_ id: String) -> String {
        var id = id
        while let next = restoredAs[id] { id = next }
        return id
    }
    /// `new` is `old` brought back by whoever deleted it.
    public func broughtBack(_ old: String, as new: String) { if old != new { restoredAs[old] = new } }
    private static let changedSince = CalendarFailure.conflict("El bloque ha cambiado después.")
    /// The event as the service has it now, whatever day is on screen: read around where the change left it and took it from.
    private func asItIs(_ after: CalendarEvent, before: CalendarEvent?) throws -> CalendarEvent {
        let id = currentID(after.eventID), times = [after, before].compactMap { $0 }.flatMap { [CalendarDates.parse($0.start), CalendarDates.parse($0.end)] }.compactMap { $0 }
        guard let first = times.min(), let last = times.max() else { throw Self.changedSince }
        let calendars = Array(Set([after, before].compactMap { $0?.calendarID }))
        let events: [CalendarEvent]
        do { events = try service.read(start: CalendarDates.range(first).start, end: CalendarDates.range(last).end, calendarIDs: calendars) }
        catch CalendarFailure.permission where service.signsIn {
            // Signed out nothing newer can be known: over the copy this change left, waiting with it for the next sign-in, when
            // Google still checks its version.
            var copy = schedule.events.first { $0.eventID == id } ?? after; copy.eventID = id; return copy
        }
        catch CalendarFailure.loading { throw CalendarFailure.unavailable("El calendario aún se está leyendo.") }
        guard var now = events.first(where: { $0.eventID == id }) else { throw CalendarFailure.conflict("El bloque ha cambiado de sitio o ya no está.") }
        // Google makes the video call after answering: asked for and not seen yet, it is there or on its way.
        if after.addMeet, now.meetURL.isEmpty { now.addMeet = true }
        return now
    }
    /// What Google answered, with the video call it was asked for and does not show yet.
    private static func asked(_ saved: CalendarEvent, by fields: CalendarEvent) -> CalendarEvent {
        var saved = saved; if fields.addMeet, saved.meetURL.isEmpty { saved.addMeet = true }; return saved
    }
    /// What a change from `before` to `after` touched, back as it was; the rest as it is in `now`.
    private static func back(_ before: CalendarEvent, from after: CalendarEvent, over now: CalendarEvent) throws -> CalendarEvent {
        var fields = now
        func give<Value: Equatable>(_ field: WritableKeyPath<CalendarEvent, Value>, _ same: (Value, Value) -> Bool = { $0 == $1 }) throws {
            guard !same(before[keyPath: field], after[keyPath: field]) else { return }
            guard same(now[keyPath: field], after[keyPath: field]) else { throw changedSince }
            fields[keyPath: field] = before[keyPath: field]
        }
        try give(\.title); try give(\.start, sameTime); try give(\.end, sameTime); try give(\.allDay)
        try give(\.notes, sameText); try give(\.location, sameText); try give(\.url); try give(\.colorID)
        try give(\.reminderMinutes); try give(\.attendees, sameGuests); try give(\.calendarID)
        // Any other change leaves the video call as it is, also the one still on its way.
        if before.addMeet != after.addMeet || before.meetURL != after.meetURL {
            // One that was taken away is another now: its link is asked for again.
            fields.meetURL = ""; fields.addMeet = before.addMeet || !before.meetURL.isEmpty
        }
        return fields
    }
    /// Creating is taken back by deleting: never with something added since.
    private static func untouched(_ made: CalendarEvent, _ now: CalendarEvent) throws {
        guard made.title == now.title, sameTime(made.start, now.start), sameTime(made.end, now.end), sameText(made.notes, now.notes),
              sameText(made.location, now.location), sameGuests(made.attendees, now.attendees) else { throw changedSince }
    }
    private static func sameTime(_ a: String, _ b: String) -> Bool { CalendarDates.parse(a) == CalendarDates.parse(b) }
    private static func sameText(_ a: String, _ b: String) -> Bool { a.trimmingCharacters(in: .whitespacesAndNewlines) == b.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Google adds Ángel to the guests as organizer; an answer to the invitation is not a change of the block.
    private static func sameGuests(_ a: [CalendarAttendee], _ b: [CalendarAttendee]) -> Bool {
        func who(_ list: [CalendarAttendee]) -> Set<String> { Set(list.filter { !$0.organizer && !$0.isSelf }.map { $0.email.lowercased() }) }
        return who(a) == who(b)
    }
    /// `url` links the block to its task (Google keeps it in `extendedProperties.private`).
    @discardableResult public func create(title: String, start: String, end: String, kind: String = "deep", url: String = "") throws -> CalendarEvent {
        var event = CalendarEvent(calendarID: settings.destination, title: title, start: start, end: end)
        event.url = url
        try validateFields(event)
        guard settings.enabled, permission == .fullAccess else { throw CalendarFailure.permission }
        guard ["deep", "shallow", "personal"].contains(kind) else { throw CalendarFailure.invalid("Tipo de bloque no válido.") }
        let saved = try service.save(event, replacing: nil)
        do { try storeKind(kind, event: saved) } catch { try service.delete(saved); throw error }
        undoReceipt = CalendarUndo(before: nil, after: saved); refreshSchedule(); return saved
    }
    /// The organizer's create (BloqueEditor, BloqueGestos 3): every field of `fields`, in its calendar or the destination.
    @discardableResult public func create(_ fields: CalendarEvent, kind: String = "deep") throws -> CalendarEvent {
        var event = fields
        if event.calendarID.isEmpty { event.calendarID = settings.destination }
        event.eventID = ""
        try validateFields(event)
        guard settings.enabled, permission == .fullAccess else { throw CalendarFailure.permission }
        guard ["deep", "shallow", "personal"].contains(kind) else { throw CalendarFailure.invalid("Tipo de bloque no válido.") }
        let saved = try service.save(event, replacing: nil)
        do { try storeKind(kind, event: saved) } catch { try service.delete(saved); throw error }
        undoReceipt = CalendarUndo(before: nil, after: saved); refreshSchedule(); return saved
    }
    /// `create(_:kind:)` without waiting for Google (a new block): on return the block reads with its final id, its kind
    /// and its undo; `done` runs on the main thread with Google's answer (a refusal takes the block away). Nil: the
    /// service only creates synchronously, so the caller uses `create`.
    public func createInBackground(_ fields: CalendarEvent, kind: String = "deep", done: @escaping (Error?) -> Void) throws -> CalendarEvent? {
        var event = fields
        if event.calendarID.isEmpty { event.calendarID = settings.destination }
        event.eventID = ""
        try validateFields(event)
        guard settings.enabled, permission == .fullAccess || (service.signsIn && !event.calendarID.isEmpty) else { throw CalendarFailure.permission }
        guard ["deep", "shallow", "personal"].contains(kind) else { throw CalendarFailure.invalid("Tipo de bloque no válido.") }
        var shownID = "", copy: CalendarEvent?
        guard let shown = try service.createInBackground(event, completion: { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let saved):
                if let copy { settleCopy(copy, born: kind, saved) }
                // The undo deletes the version Google keeps now, not the one shown while it answered.
                if undoReceipt?.after?.eventID == saved.eventID, undoReceipt?.before == nil { undoReceipt = CalendarUndo(before: nil, after: saved) }
                refreshSchedule(); done(nil)
            case .failure(let error):
                if undoReceipt?.after?.eventID == shownID { undoReceipt = nil }
                refreshSchedule(); done(error)
            }
        }) else { return nil }
        shownID = shown.eventID; copy = shown
        undoReceipt = CalendarUndo(before: nil, after: shown); refreshSchedule()
        do { try storeKind(kind, event: shown) } catch {
            // The event is already queued for Google: only throw if rollback cancelled/deleted it cleanly,
            // otherwise return `shown` so callers never retry and duplicate the event in Google Calendar.
            let rolledBack: Bool
            if let queued = try? service.deleteInBackground(shown, completion: { _ in }), queued { rolledBack = true }
            else if (try? service.delete(shown)) != nil { rolledBack = true }
            else { rolledBack = false }
            if rolledBack {
                undoReceipt = nil; refreshSchedule()
                throw error
            }
            syncError = error.localizedDescription
        }
        return shown
    }
    /// `remove` of one occurrence or block without waiting for Google: on return it no longer reads and «Deshacer» is ready;
    /// `done` brings Google's answer (a refusal puts it back). False: the service deletes only synchronously, use `remove`.
    public func removeInBackground(_ expected: CalendarEvent, done: @escaping (Error?) -> Void) throws -> Bool {
        try validateOwned(expected)
        guard !expected.recurrent || service.editsOccurrences else { throw CalendarFailure.invalid("Los eventos recurrentes se eliminan en Calendario de macOS.") }
        guard try service.deleteInBackground(expected, completion: { [weak self] error in
            guard let self else { return }
            if error != nil, undoReceipt?.restore?.eventID == expected.eventID { undoReceipt = nil }
            refreshSchedule(); done(error)
        }) else { return false }
        var restore = expected; restore.recurrence = []; restore.addMeet = !expected.meetURL.isEmpty; restore.meetURL = ""
        undoReceipt = CalendarUndo(before: nil, after: nil, restore: restore); conflict = nil; refreshSchedule()
        return true
    }
    /// The organizer's edit: own events, with guests or not. One occurrence keeps its undo; a series change has none.
    @discardableResult public func update(_ expected: CalendarEvent, to fields: CalendarEvent, scope: CalendarScope = .this) throws -> CalendarEvent {
        try validateOwned(expected); try validateFields(fields)
        if fields.start != expected.start || fields.end != expected.end { try updatePlan(expected) }
        do {
            if scope != .this, expected.recurrent {
                let saved = try service.saveSeries(fields, occurrence: expected, scope: scope)
                undoReceipt = nil; conflict = nil; refreshSchedule(); return saved
            }
            guard !expected.recurrent || service.editsOccurrences else { throw CalendarFailure.invalid("Los cambios de serie se hacen en Calendario de macOS.") }
            let saved = try service.save(fields, replacing: expected)
            // An event that became a series has no undo, like any series change.
            undoReceipt = saved.recurrent && !expected.recurrent ? nil : CalendarUndo(before: expected, after: Self.asked(saved, by: fields))
            conflict = nil; refreshSchedule(); return saved
        } catch let error as CalendarFailure {
            if case .conflict = error { conflict = CalendarEditConflict(message: error.localizedDescription, expected: expected, fields: fields, deleting: false) }
            throw error
        }
    }
    /// What would be refused now of its series, which has a change still on its way. `fields` nil: it is deleted.
    public func held(_ event: CalendarEvent, to fields: CalendarEvent?) -> Set<CalendarScope> { service.held(event, to: fields) }
    /// `update` of one occurrence without waiting for the store (a dragged block): on return the event reads with
    /// its new fields and undo is already live (even while Google answers); `done` runs on the main thread when the
    /// store answers, updating undo to Google's confirmed version or reporting the error (with the old fields back).
    /// False: the store writes only synchronously, so the caller uses `update`.
    public func updateInBackground(_ expected: CalendarEvent, to fields: CalendarEvent,
                                   done: @escaping (Error?) -> Void) throws -> Bool {
        try validateOwned(expected); try validateFields(fields)
        guard service.savesInBackground, !expected.recurrent || service.editsOccurrences else { return false }
        if fields.start != expected.start || fields.end != expected.end { try updatePlan(expected) }
        let startsSeries = !expected.recurrent && !fields.recurrence.isEmpty
        var optimistic = fields
        optimistic.eventID = expected.eventID; optimistic.seriesID = expected.seriesID; optimistic.originalStart = expected.originalStart
        service.saveInBackground(fields, replacing: expected) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let saved):
                if !startsSeries && !(saved.recurrent && !expected.recurrent) {
                    undoReceipt = CalendarUndo(before: expected, after: Self.asked(saved, by: fields))
                } else { undoReceipt = nil }
                conflict = nil; refreshSchedule(); done(nil)
            case .failure(let error):
                if undoReceipt?.after?.eventID == expected.eventID { undoReceipt = nil }
                if case CalendarFailure.conflict = error {
                    conflict = CalendarEditConflict(message: error.localizedDescription, expected: expected, fields: fields, deleting: false)
                }
                refreshSchedule(); done(error)
            }
        }
        undoReceipt = startsSeries ? nil : CalendarUndo(before: expected, after: optimistic)
        refreshSchedule()
        return true
    }
    /// Series update (`.following` or `.all`) without waiting for Google: never blocks the main thread.
    public func updateSeriesInBackground(_ expected: CalendarEvent, to fields: CalendarEvent, scope: CalendarScope,
                                         done: @escaping (Error?) -> Void) throws -> Bool {
        try validateOwned(expected); try validateFields(fields)
        guard service.savesInBackground else { return false }
        if scope == .this || !expected.recurrent {
            return try updateInBackground(expected, to: fields, done: done)
        }
        if fields.start != expected.start || fields.end != expected.end { try updatePlan(expected) }
        guard try service.saveSeriesInBackground(fields, occurrence: expected, scope: scope, completion: { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                undoReceipt = nil; conflict = nil; refreshSchedule(); done(nil)
            case .failure(let error):
                if case CalendarFailure.conflict = error {
                    conflict = CalendarEditConflict(message: error.localizedDescription, expected: expected, fields: fields, deleting: false)
                }
                refreshSchedule(); done(error)
            }
        }) else { return false }
        undoReceipt = nil; refreshSchedule()
        return true
    }
    /// Series delete (`.following` or `.all`) without waiting for Google: never blocks the main thread.
    public func removeSeriesInBackground(_ expected: CalendarEvent, scope: CalendarScope,
                                         done: @escaping (Error?) -> Void) throws -> Bool {
        try validateOwned(expected)
        guard service.savesInBackground else { return false }
        if scope == .this || !expected.recurrent {
            return try removeInBackground(expected, done: done)
        }
        guard try service.deleteSeriesInBackground(expected, scope: scope, completion: { [weak self] error in
            guard let self else { return }
            refreshSchedule(); done(error)
        }) else { return false }
        undoReceipt = nil; conflict = nil; refreshSchedule()
        return true
    }
    /// The organizer's delete («Deshacer» recreates one occurrence or block; a series has no undo).
    public func remove(_ expected: CalendarEvent, scope: CalendarScope = .this) throws {
        try validateOwned(expected)
        if scope != .this, expected.recurrent {
            try service.deleteSeries(expected, scope: scope); undoReceipt = nil; conflict = nil; refreshSchedule(); return
        }
        guard !expected.recurrent || service.editsOccurrences else { throw CalendarFailure.invalid("Los eventos recurrentes se eliminan en Calendario de macOS.") }
        try service.delete(expected)
        var restore = expected; restore.recurrence = []; restore.addMeet = !expected.meetURL.isEmpty; restore.meetURL = ""
        undoReceipt = CalendarUndo(before: nil, after: nil, restore: restore); conflict = nil; refreshSchedule()
    }
    func validateOwned(_ event: CalendarEvent) throws {
        guard settings.enabled, permission == .fullAccess else { throw CalendarFailure.permission }
        guard event.ownedEditable, !event.isSegment else { throw CalendarFailure.invalid("Solo lectura: evento ajeno o tramo de sesión.") }
    }
    /// `event`: what answered for `copy`. Another one: the calendar never let it go, and it goes on being the same. `born`: the kind the copy was made with.
    private func settleCopy(_ copy: CalendarEvent, born: String, _ event: CalendarEvent) {
        guard !copy.eventID.isEmpty, event.eventID != copy.eventID else { return }
        restoredAs[event.eventID] = nil; restoredAs[copy.eventID] = event.eventID
        if workKind(copy) != born { try? storeKind(workKind(copy), event: event) }
        onKept(copy.eventID, event.eventID)
    }
    /// The last change of the calendar.
    public func undo() throws { try undo(undoTicket) }
    /// «Deshacer» without waiting for Google: the block reads as before at once, queued behind the write it undoes; a
    /// refusal comes back through `onFailure` with the block as Google keeps it.
    private func applyUndoInBackground(_ receipt: CalendarUndo, refused: @escaping (Error) -> Void) throws {
        let answered: (Error?) -> Void = { [weak self] error in
            guard let self else { return }
            refreshSchedule()
            if let error { syncError = error.localizedDescription; onFailure(error); refused(error) }
            onChange(.storeChanged)
        }
        if let restore = receipt.restore {
            var fields = restore; fields.eventID = ""; fields.seriesID = ""; fields.originalStart = ""; fields.recurrent = false
            var copy: CalendarEvent?, born = ""
            let shown = try CalendarAsker.$instead.withValue(restore.eventID) { try service.createInBackground(fields) { [weak self] result in
                if case .success(let event) = result, let copy { self?.settleCopy(copy, born: born, event) }
                answered(result.failure)
            } }
            copy = shown; born = shown.map(workKind) ?? ""
            if let shown { restoredEventID = shown.eventID }
            else { restoredEventID = try service.save(fields, replacing: nil).eventID }
        } else if let before = receipt.before, let after = receipt.after {
            service.saveInBackground(before, replacing: after) { answered($0.failure) }
        } else if let after = receipt.after {
            if try !service.deleteInBackground(after, completion: answered) { try service.delete(after) }
        }
    }
    private func applyUndo(_ receipt: CalendarUndo) throws {
        if let restore = receipt.restore {
            var fields = restore; fields.eventID = ""; fields.seriesID = ""; fields.originalStart = ""; fields.recurrent = false
            restoredEventID = try service.save(fields, replacing: nil).eventID
        } else if let before = receipt.before {
            _ = try service.save(before, replacing: receipt.after)
        } else if let after = receipt.after { try service.delete(after) }
    }
    func validateFields(_ event: CalendarEvent) throws {
        guard !event.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, event.title.count <= 180,
              let start = CalendarDates.parse(event.start), let end = CalendarDates.parse(event.end), end > start,
              end.timeIntervalSince(start) <= 7 * 86400 else { throw CalendarFailure.invalid("Escribe un título de hasta 180 caracteres y un intervalo válido de hasta siete días.") }
    }
}

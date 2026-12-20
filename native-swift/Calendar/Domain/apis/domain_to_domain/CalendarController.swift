import Foundation

public final class CalendarController {
    let storage: any CalendarSettingsStorage
    let service: any CalendarService
    let reading: any SessionsReading
    let metadata: any SessionCalendarMetadata
    let deletions: any CalendarDeletionStorage
    let clock: () -> Date
    let recording: (any CalendarWorkRecording)?
    public let segmentEditing: (any CalendarSegmentEditing)?
    public internal(set) var settings: CalendarSettings
    public internal(set) var calendars: [CalendarOption] = []
    public internal(set) var upcoming = CalendarQuery(), agenda = CalendarQuery(), schedule = CalendarQuery()
    public internal(set) var syncError = "", conflict: CalendarEditConflict?
    public internal(set) var range: CalendarRange
    public internal(set) var week = false
    public var beforeSynchronization: () throws -> Void = {}
    public var onChange: (CalendarChange) -> Void = { _ in }
    /// A write sent in the background that Google refused or never answered; the item stays pending for the next pass.
    public var onFailure: (Error) -> Void = { _ in }
    /// Asks the owner of the synchronization passes for another one (an answer left work behind). Without an owner the controller runs it.
    public var requestSynchronization: (() -> Void)?
    /// Ledger keys whose write was sent and not answered yet: one request per item at a time, so its events stay in order.
    var inFlight: Set<String> = []
    /// Keys a pass skipped (an item or its deletion) because their write was in flight: their own answer asks for another pass.
    var resyncAfterFlight: Set<String> = []
    var dismissed: Set<String> = [], detached: String?, lastPreparation: CalendarEvent?
    var previousObjective = "", preparedKey: String?, preparedTitle = ""
    var undoReceipt: CalendarUndo?, overlapUndo: CalendarUndo?, overlapExpiry: Date?
    public var permission: CalendarPermission { service.permission }
    @inline(never) public var isSessionActive: Bool { reading.snapshot().active != nil }
    public var canUndo: Bool { undoReceipt != nil }
    /// The event the last «Deshacer» of a delete created again (a deleted event comes back under a new id).
    public internal(set) var restoredEventID: String?
    public init(storage: any CalendarSettingsStorage, deletions: any CalendarDeletionStorage,
                service: any CalendarService, reading: any SessionsReading, metadata: any SessionCalendarMetadata,
                segmentEditing: (any CalendarSegmentEditing)? = nil, recording: (any CalendarWorkRecording)? = nil, clock: @escaping () -> Date = Date.init) throws {
        self.storage = storage; self.deletions = deletions; self.service = service
        self.reading = reading; self.metadata = metadata; self.segmentEditing = segmentEditing; self.recording = recording; self.clock = clock
        let loaded=try storage.load()
        settings = CalendarSettings(loaded); range = CalendarDates.range(clock())
        if loaded["calendarVisibleIDs"] == nil, !settings.destination.isEmpty {
            try storage.apply(SettingsPatch(["calendarVisibleIDs":.array([.string(settings.destination)])]))
        }
        service.onChange = { [weak self] reason in self?.handleChange(reason) }
    }
    func persist(_ patch: SettingsPatch) throws {
        try storage.apply(patch); settings = CalendarSettings(try storage.load()); onChange(.selection)
    }
    public func configure(enabled: Bool, destination: String? = nil, visibleIDs: [String]? = nil) throws {
        var values: [String: StoredValue] = ["calendarEnabled": .bool(enabled)]
        if let destination { values["calendarID"] = .string(destination) }
        if visibleIDs == nil, try storage.load()["calendarVisibleIDs"] == nil, let destination, !destination.isEmpty {
            values["calendarVisibleIDs"] = .array([.string(settings.destination.isEmpty ? destination:settings.destination)])
        }
        if let visibleIDs { values["calendarVisibleIDs"] = .array(Array(Set(visibleIDs)).sorted().map(StoredValue.string)) }
        try persist(SettingsPatch(values))
    }
    public func requestPermission(_ completion: @escaping (CalendarPermission) -> Void) {
        service.requestPermission(completion)
    }
    /// `otherSessionRuns`: the caller knows the running session is on another event, so this one may change.
    public func setKind(_ kind: String, event: CalendarEvent, otherSessionRuns: Bool = false) throws {
        guard otherSessionRuns || !isSessionActive else { throw CalendarFailure.invalid("Termina la sesión actual para cambiar su clasificación.") }
        guard ["deep", "shallow", "personal", "hidden"].contains(kind) else { throw CalendarFailure.invalid("Tipo de bloque no válido.") }
        try storeKind(kind, event: event)
    }
    func storeKind(_ kind: String, event: CalendarEvent) throws {
        var next = settings.overrides; next[overrideKey(event)] = kind
        try persist(SettingsPatch(["calendarOverrides": .object(next.mapValues(StoredValue.string))]))
    }
    public func setRange(_ date: Date, week: Bool, wide: Bool = true) {
        self.week = week && wide; range = CalendarDates.range(date, week: self.week)
    }
    public func shiftRange(_ count: Int) {
        setRange(Calendar.current.date(byAdding: .day, value: count * (week ? 7 : 1), to: range.start)!, week: week)
    }
}

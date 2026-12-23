import Foundation

/// The raw records of one calendar, by event id. A real calendar holds 2.000 and a day shows ten, so they stay as the text
/// Google's cache has of them (its file, mapped: the system can drop and read again those pages at will) and only the
/// ones asked for become values. What every read needs of all of them (hours, series, exceptions) is in `index`.
struct GoogleRawMap {
    /// The text the records came in, and where each one is.
    private var text = Data(), places: [String: Range<Int>] = [:]
    /// Those written since then.
    private var fresh: [String: GoogleRawRecord] = [:]
    private(set) var index = GoogleCalendarRecurrence.Index()

    init() {}
    /// Records just read from Google, packed as text at once.
    init(_ records: [String: GoogleRawRecord]) {
        let encoder = JSONEncoder()
        for (id, record) in records {
            guard let data = try? encoder.encode(record) else { fresh[id] = record; index.insert(id, .init(record)); continue }
            places[id] = text.count..<text.count + data.count; text.append(data); index.insert(id, .init(record))
        }
        index.settle()
    }
    /// The records written in `text` at `places` (the cache's file).
    init(text: Data, places: [String: Range<Int>]) {
        self.text = text
        let decoder = JSONDecoder()
        for (id, place) in places {
            autoreleasepool {
                guard let record = try? decoder.decode(GoogleRawIndexed.self, from: Self.slice(text, place)) else { return }
                self.places[id] = place; index.insert(id, record)
            }
        }
        index.settle()
    }

    var count: Int { places.count + fresh.count }
    subscript(id: String) -> GoogleRawRecord? {
        get { fresh[id] ?? places[id].flatMap { Self.record(text, $0) } }
        set {
            places[id] = nil; fresh[id] = newValue
            index.remove(id)
            if let newValue { index.insert(id, .init(newValue)); index.settle() }
        }
    }
    /// Every exception of a series that is gone.
    mutating func removeOverrides(of series: String) { for id in index.overrideIDs(of: series) { self[id] = nil } }
    mutating func removeAll(where matches: (String) -> Bool) {
        for id in Array(places.keys) + Array(fresh.keys) where matches(id) { self[id] = nil }
    }

    private static func record(_ text: Data, _ place: Range<Int>) -> GoogleRawRecord? {
        try? JSONDecoder().decode(GoogleRawRecord.self, from: slice(text, place))
    }
    private static func slice(_ text: Data, _ place: Range<Int>) -> Data { text.subdata(in: text.startIndex + place.lowerBound..<text.startIndex + place.upperBound) }
    /// `{"id":{…},…}`, the untouched ones copied as they are.
    func write(into data: inout Data) throws {
        let encoder = JSONEncoder()
        var first = true
        func name(_ id: String) throws { if !first { data.append(UInt8(ascii: ",")) }; first = false; data.append(try encoder.encode(id)); data.append(UInt8(ascii: ":")) }
        data.append(UInt8(ascii: "{"))
        for (id, place) in places.sorted(by: { $0.value.lowerBound < $1.value.lowerBound }) {
            try name(id); data.append(text[text.startIndex + place.lowerBound..<text.startIndex + place.upperBound])
        }
        for (id, record) in fresh.sorted(by: { $0.key < $1.key }) { try name(id); data.append(try encoder.encode(record)) }
        data.append(UInt8(ascii: "}"))
    }
}

/// The few fields of a record its calendar's index is made of: opening the app reads these of 2.000 records, not all of each.
struct GoogleRawIndexed: Decodable {
    struct Event: Decodable {
        var start: String, end: String, seriesID: String, originalStart: String, allDay: Bool, cancelled: Bool, recurrence: [String]
    }
    var event: Event, timeZone: String?
    init(_ record: GoogleRawRecord) {
        let event = record.event
        self.event = Event(start: event.start, end: event.end, seriesID: event.seriesID, originalStart: event.originalStart, allDay: event.allDay,
                           cancelled: event.cancelled, recurrence: event.recurrence)
        timeZone = record.timeZone
    }
}

/// Finds the parts of a JSON text without turning them into values: only as much JSON as our own cache file needs.
enum JSONParts {
    /// The members of the object that starts at `start` (its «{»): each name with the range of its value. nil: not an object.
    static func members(_ data: Data, at start: Int = 0) -> [(name: String, value: Range<Int>)]? {
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            var at = skip(bytes, start), found: [(String, Range<Int>)] = []
            guard at < bytes.count, bytes[at] == UInt8(ascii: "{") else { return nil }
            at = skip(bytes, at + 1)
            if at < bytes.count, bytes[at] == UInt8(ascii: "}") { return found }
            while at < bytes.count {
                guard bytes[at] == UInt8(ascii: "\""), let close = end(bytes, at) else { return nil }
                let quoted = Data(bytes[at..<close])
                let name = quoted.contains(UInt8(ascii: "\\")) ? (try? JSONDecoder().decode(String.self, from: quoted)) : String(decoding: quoted.dropFirst().dropLast(), as: UTF8.self)
                at = skip(bytes, close)
                guard let name, at < bytes.count, bytes[at] == UInt8(ascii: ":") else { return nil }
                at = skip(bytes, at + 1)
                guard let last = end(bytes, at) else { return nil }
                found.append((name, at..<last)); at = skip(bytes, last)
                guard at < bytes.count else { return nil }
                if bytes[at] == UInt8(ascii: "}") { return found }
                guard bytes[at] == UInt8(ascii: ",") else { return nil }
                at = skip(bytes, at + 1)
            }
            return nil
        }
    }
    private static func skip(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int) -> Int {
        var at = start
        while at < bytes.count, [0x20, 0x0A, 0x0D, 0x09].contains(bytes[at]) { at += 1 }
        return at
    }
    /// Just past the value that starts at `start`.
    private static func end(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int) -> Int? {
        var at = start, depth = 0, quoted = false
        while at < bytes.count {
            let byte = bytes[at]
            if quoted {
                if byte == UInt8(ascii: "\\") { at += 1 } else if byte == UInt8(ascii: "\"") { quoted = false; if depth == 0 { return at + 1 } }
            } else {
                switch byte {
                case UInt8(ascii: "\""): quoted = true
                case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
                case UInt8(ascii: "}"), UInt8(ascii: "]"):
                    if depth == 0 { return at > start ? at : nil }
                    depth -= 1; if depth == 0 { return at + 1 }
                case UInt8(ascii: ","): if depth == 0 { return at > start ? at : nil }
                default: break
                }
            }
            at += 1
        }
        return nil
    }
}

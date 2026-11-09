import Foundation

/// Apple's undocumented Biome segment container. Everything is bounds-checked: malformed bytes
/// return nil or skip a record, never trap.
///
/// - v2 (macOS 14+): 32-byte header (`SEGB`, entry count, creation time, padding); records
///   from offset 32, each aligned to 4; a trailer of 16-byte entries (end offset relative to 32,
///   state, time) at the end of the file. State 3 marks a deleted record.
/// - v1: `SEGB` at offset 52 of a 56-byte header (end-of-data offset at 0); each record has a
///   32-byte header (length, state, two times) and is aligned to 8.
enum SEGB {
    static func records(_ bytes: [UInt8]) -> [ArraySlice<UInt8>]? {
        if bytes.count >= 32, bytes[0..<4].elementsEqual("SEGB".utf8) { return version2(bytes) }
        if bytes.count >= 56, bytes[52..<56].elementsEqual("SEGB".utf8) { return version1(bytes) }
        return nil
    }

    private static func version2(_ bytes: [UInt8]) -> [ArraySlice<UInt8>]? {
        let count = Int(int32(bytes, 4) ?? -1)
        let trailer = bytes.count - 16 * count
        guard count >= 0, trailer >= 32 else { return nil }
        let entries = (0..<count).compactMap { index -> (end: Int, state: Int32)? in
            let offset = trailer + 16 * index
            guard let end = int32(bytes, offset), let state = int32(bytes, offset + 4) else { return nil }
            return (Int(end), state)
        }.sorted { $0.end < $1.end }
        var records: [ArraySlice<UInt8>] = [], start = 0
        for entry in entries {
            let lower = 32 + start, upper = 32 + entry.end
            guard lower <= upper, upper <= trailer else { return nil }
            if entry.state != 3 { records.append(bytes[lower..<upper]) }
            start = (entry.end + 3) & ~3
        }
        return records
    }

    private static func version1(_ bytes: [UInt8]) -> [ArraySlice<UInt8>]? {
        guard let endValue = int32(bytes, 0) else { return nil }
        let end = min(Int(endValue), bytes.count)
        var records: [ArraySlice<UInt8>] = [], offset = 56
        while offset + 32 <= end, let length = int32(bytes, offset), let state = int32(bytes, offset + 4), length > 0 {
            let upper = offset + 32 + Int(length)
            guard upper <= end else { break }
            if state != 3 { records.append(bytes[(offset + 32)..<upper]) }
            offset = (upper + 7) & ~7
        }
        return records
    }

    static func int32(_ bytes: [UInt8], _ offset: Int) -> Int32? {
        guard offset >= 0, offset + 4 <= bytes.count else { return nil }
        let value = (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[offset + $1]) << (8 * UInt32($1)) }
        return Int32(bitPattern: value)
    }
}

/// One App.InFocus record: protobuf field 3 (varint, 1 = came to foreground, 0 = left),
/// field 4 (double, seconds since 2001-01-01) and field 6 (bundle ID). Other fields are skipped.
struct InFocusEvent: Equatable {
    var starting: Bool
    var time: Date
    var bundleID: String

    /// Records may start with a small container header (v2 uses 8 bytes: CRC and an unknown
    /// word), so the message is searched at the first offsets where it decodes completely.
    static func parse(_ record: ArraySlice<UInt8>) -> InFocusEvent? {
        let bytes = Array(record)
        let offsets = [8, 0] + (1..<max(1, min(24, bytes.count))).filter { $0 != 8 }
        for offset in offsets where offset < bytes.count {
            if let event = message(bytes, from: offset) { return event }
        }
        return nil
    }

    private static func message(_ bytes: [UInt8], from start: Int) -> InFocusEvent? {
        var reader = ProtobufReader(bytes: bytes, index: start)
        var starting: Bool?, time: Double?, bundle: String?
        while let field = reader.next() {
            switch (field.number, field.value) {
            case (3, .varint(let value)):
                guard value <= 1 else { return nil }
                starting = value == 1
            case (4, .fixed64(let raw)): time = Double(bitPattern: raw)
            case (6, .bytes(let value)): bundle = String(bytes: value, encoding: .utf8)
            default: break
            }
        }
        guard !reader.failed, let starting, let time, time.isFinite, time > 0, time < 4e9,
              let bundle, !bundle.isEmpty, bundle.count <= 255 else { return nil }
        return InFocusEvent(starting: starting, time: Date(timeIntervalSinceReferenceDate: time), bundleID: bundle)
    }
}

/// Minimal top-level protobuf field reader; stops at the end or at zero padding.
struct ProtobufReader {
    enum Value { case varint(UInt64), fixed64(UInt64), bytes(ArraySlice<UInt8>), fixed32 }

    let bytes: [UInt8]
    var index: Int
    private(set) var failed = false

    init(bytes: [UInt8], index: Int) {
        self.bytes = bytes
        self.index = index
    }

    mutating func next() -> (number: UInt64, value: Value)? {
        guard index < bytes.count else { return nil }
        if bytes[index] == 0 {
            failed = !bytes[index...].allSatisfy { $0 == 0 }
            return nil
        }
        guard let tag = varint(), let value = value(wireType: tag & 7) else {
            failed = true
            return nil
        }
        return (tag >> 3, value)
    }

    private mutating func value(wireType: UInt64) -> Value? {
        switch wireType {
        case 0: return varint().map(Value.varint)
        case 1: return take(8).map { .fixed64($0.reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }) }
        case 2: return varint().flatMap { $0 <= UInt64(bytes.count - index) ? take(Int($0)).map(Value.bytes) : nil }
        case 5: return take(4).map { _ in .fixed32 }
        default: return nil
        }
    }

    private mutating func take(_ count: Int) -> ArraySlice<UInt8>? {
        guard index + count <= bytes.count else { return nil }
        defer { index += count }
        return bytes[index..<(index + count)]
    }

    private mutating func varint() -> UInt64? {
        var value: UInt64 = 0
        for shift in stride(from: 0, to: 64, by: 7) {
            guard index < bytes.count else { return nil }
            let byte = bytes[index]
            index += 1
            value |= UInt64(byte & 0x7f) << UInt64(shift)
            if byte & 0x80 == 0 { return value }
        }
        return nil
    }
}

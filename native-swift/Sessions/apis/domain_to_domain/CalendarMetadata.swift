import Foundation

// Opaque values owned by Calendar. Sessions only validates the allowed metadata keys.
public enum CalendarValue: Codable, Equatable, Sendable {
    case string(String), number(Double), bool(Bool), object([String: CalendarValue]), array([CalendarValue]), null
    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .null }
        else if let result = try? value.decode(Bool.self) { self = .bool(result) }
        else if let result = try? value.decode(String.self) { self = .string(result) }
        else if let result = try? value.decode(Double.self) { self = .number(result) }
        else if let result = try? value.decode([String: CalendarValue].self) { self = .object(result) }
        else { self = .array(try value.decode([CalendarValue].self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case .string(let item): try value.encode(item)
        case .number(let item): try value.encode(item)
        case .bool(let item): try value.encode(item)
        case .object(let item): try value.encode(item)
        case .array(let item): try value.encode(item)
        }
    }
}
public struct CalendarSyncFields: Codable, Equatable, Sendable {
    public static let keys: Set<String> = ["calendarEvent", "calendarPending", "calendarTarget", "calendarAttempt",
        "calendarConflict", "calendarAccepted", "calendarDeleted", "calendarRestore", "plannedEvent"]
    public let values: [String: CalendarValue]
    public init(_ values: [String: CalendarValue]) throws {
        guard Set(values.keys).isSubset(of: Self.keys) else { throw SessionFailure.invalidConfiguration }
        self.values = values
    }
}
public protocol SessionCalendarMetadata: AnyObject {
    func calendarMetadata(sessionID: String, segmentIndex: Int?) -> CalendarSyncFields?
    func updateCalendarMetadata(sessionID: String, segmentIndex: Int?, fields: CalendarSyncFields) throws
}

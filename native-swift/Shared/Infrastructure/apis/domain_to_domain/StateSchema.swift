import Foundation

/// Schema of state.json, so that updating and rolling back are both safe.
///
/// `version` is the schema the document was last written with; `readableBy` is the oldest schema that can
/// read *and* write it without losing anything (unknown keys are always preserved by the transaction).
/// A change that older builds may safely ignore bumps `version` only; a change they would corrupt bumps
/// `readableBy` too. A build refuses, without writing, a document whose `readableBy` is above `supported`.
public enum StateSchema {
    /// Highest schema this build understands; new documents are written with it.
    public static let supported = 1
    public static let versionKey = "version"
    public static let readableByKey = "readableBy"

    /// Throws `StateSchemaRefusal` when this build must not touch `envelope`.
    public static func check(_ envelope: [String: Any], supported: Int = supported) throws {
        guard let version = envelope[versionKey] as? Int, version >= 1 else { throw StateSchemaRefusal.unversioned }
        let readableBy = envelope[readableByKey] as? Int ?? version
        if readableBy > supported { throw StateSchemaRefusal.newer(version: version, readableBy: readableBy, supported: supported) }
    }

    /// Marks a document this build is about to write. Never lowers what a newer build declared.
    static func stamp(_ envelope: inout [String: Any]) {
        let version = envelope[versionKey] as? Int ?? supported
        envelope[versionKey] = max(version, supported)
        envelope[readableByKey] = max(envelope[readableByKey] as? Int ?? 1, 1)
    }
}

public enum StateSchemaRefusal: LocalizedError, Equatable {
    case unversioned
    case newer(version: Int, readableBy: Int, supported: Int)
    public var errorDescription: String? {
        switch self {
        case .unversioned: return "state.json no indica su versión de esquema; no se ha modificado."
        case let .newer(version, readableBy, supported):
            return "state.json es de una versión más nueva de Deep Work (esquema \(version), necesita \(readableBy); " +
                "esta versión entiende hasta \(supported)). Actualiza Deep Work: el archivo no se ha modificado."
        }
    }
}

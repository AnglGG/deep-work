import Foundation

// Example consumer: export takes a Sessions port, never an Infrastructure dependency.
public func exportHistory(_ records: [SessionRecord], using exporter: any SessionRecordExporting) throws -> Data {
    try exporter.exportSessionRecords(records)
}

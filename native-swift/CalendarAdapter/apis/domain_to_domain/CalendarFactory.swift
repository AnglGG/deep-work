import Foundation

public func makeCalendarController(directory: URL, service: any CalendarService,
                                   reading: any SessionsReading, metadata: any SessionCalendarMetadata,
                                   segmentEditing: (any CalendarSegmentEditing)? = nil,
                                   clock: @escaping () -> Date = Date.init) throws -> CalendarController {
    let document = CompatibleDocument.open(directory: directory)
    return try CalendarController(storage: document.calendarSettings(), deletions: document.calendarDeletions(),
        service: service, reading: reading, metadata: metadata, segmentEditing: segmentEditing, clock: clock)
}

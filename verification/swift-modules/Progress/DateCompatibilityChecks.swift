import Foundation
@testable import Progress

func dateCompatibilityChecks(_ checks: Checks) throws {
    let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let plain = ISO8601DateFormatter()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
    let stamps = ["2026-10-24T12:00:00Z", "2026-10-24T12:00:00.123Z",
        "2026-10-24T12:00:00.1+02:00", "2026-10-24T12:00:00.123456789+02:00",
        "2026-10-24T12:00:00-05:30", "2026-10-24T12:00:00+0200", "2026-03-29T00:59:59.999Z",
        "2026-03-29T01:00:00Z", "2026-10-25T00:59:59.999Z", "2026-10-25T01:00:00Z",
        "2026-10-24T22:00:00Z", "2026-10-24T23:00:00Z", "bad", "", "2026-10-24", "2026-10-24 12:00:00Z"]
    for stamp in stamps {
        let before = iso.date(from: stamp) ?? plain.date(from: stamp)
        let after = ProgressAggregation.date(stamp)
        try checks.expect("Legacy date validity: " + stamp, (before == nil) == (after == nil))
        if let before, let after {
            try checks.expect("Legacy date instant/local day: " + stamp,
                abs(before.timeIntervalSince(after)) < 0.001 && calendar.isDate(before, inSameDayAs: after))
        }
    }
}

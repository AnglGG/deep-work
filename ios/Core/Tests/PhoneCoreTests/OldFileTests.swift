import XCTest
@testable import PhoneCore

/// The file the installed app wrote, without anything added since: it opens whole, and nothing in it is taken for deleted.
final class OldFileTests: XCTestCase {
    func testAFileOfTheAppBeforeOpensWhole() throws {
        let file = URL.temporaryDirectory.appendingPathComponent("vieja-\(UUID()).json"); defer { try? FileManager.default.removeItem(at: file) }
        try Data(Self.old.utf8).write(to: file)
        let agenda = try FileAgendaStore(url: file).read()
        XCTAssertEqual(agenda.tasks.map(\.title), ["Probar Deep Work", "Comprar pan"]); XCTAssertEqual(agenda.tasks[0].due?.description, "2026-12-23"); XCTAssertTrue(agenda.tasks[1].done)
        XCTAssertEqual(agenda.blocks.first?.title, "Foco"); XCTAssertEqual(agenda.blocks.first?.work?.pauses.count, 1); XCTAssertEqual(agenda.reminders.first?.yearly, true)
    }
    static let old = #"{"blocks":[{"end":819640800,"id":"b","isEvent":false,"project":"P","start":819637200,"tasks":["t"],"title":"Foco","work":{"end":819640800,"pauses":[{"end":819638400,"start":819638000}],"start":819637200}}],"reminders":[{"day":"2027-01-14","id":"r","title":"Cumpleaños de Luis","yearly":true}],"tasks":[{"done":false,"due":"2026-12-23","id":"t","priority":1,"project":"Estudio","title":"Probar Deep Work"},{"done":true,"id":"u","project":"","title":"Comprar pan"}],"version":1}"#
}

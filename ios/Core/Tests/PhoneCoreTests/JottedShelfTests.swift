import XCTest
@testable import PhoneCore

final class JottedShelfTests: XCTestCase {
    private let suite = "estante-" + UUID().uuidString
    private var shelf: JottedShelf { JottedShelf(UserDefaults(suiteName: suite)) }
    override func tearDown() { UserDefaults().removePersistentDomain(forName: suite) }

    /// «No he oído nada» after having written something down: touched, it is not the other time that is taken back.
    func testOnlyWhatTheCardSaysIsTakenBack() {
        let undo = JottedUndo(["pan"], before: nil, after: Agenda())
        shelf.says(undo); XCTAssertEqual(shelf.undo, undo); shelf.says(nil); XCTAssertNil(shelf.undo, "the card says another thing now")
    }
    /// Said, and not saved then nor when the app was opened: once it can be, it is written down once.
    func testWhatWasSaidIsWrittenDownOnce() {
        shelf.keep(CaptureSession("Comprar pan"), .saying)
        let one = shelf.take(.saying); XCTAssertEqual(one?.text, "Comprar pan"); shelf.keep(one, .typing) // It could not be saved: it is in the sheet's place, as it is while it is typed.
        XCTAssertEqual(shelf.take(.typing)?.text, "Comprar pan", "not lost"); shelf.keep(nil, .typing) // Saved at last.
        XCTAssertNil(shelf.take(.typing)); XCTAssertNil(shelf.take(.saying), "or it would be there twice")
    }
    /// The app dies right after opening: what was said is still somewhere.
    func testTakenItIsStillKept() {
        shelf.keep(CaptureSession("Comprar pan"), .saying); _ = shelf.take(.saying); XCTAssertNotNil(shelf.take(.typing) ?? shelf.take(.saying))
        shelf.keep(CaptureSession("Llamar"), .typing); XCTAssertEqual(shelf.take(.typing)?.text, "Llamar"); shelf.keep(CaptureSession(""), .typing); XCTAssertNil(shelf.take(.typing))
    }
}

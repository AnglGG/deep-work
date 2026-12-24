import XCTest
@testable import PhoneCore

final class TitleEditTests: XCTestCase {
    /// The sheet is open, with the cursor in the title and nothing written, and the Mac gives it another name: closing it does not take that away.
    func testUntouchedItFollowsTheMac() {
        var edit = TitleEdit("Llamar a Marta"); XCTAssertNil(edit.change)
        edit.arrived("Llamar a Marta por la tarde"); XCTAssertEqual(edit.text, "Llamar a Marta por la tarde"); XCTAssertNil(edit.change, "nothing to save")
    }
    /// Written here, it is his, whatever comes; and once saved it follows again.
    func testWhatHeWroteStays() {
        var edit = TitleEdit("Llamar a Marta"); edit.text += " y a Luis"; edit.arrived("Otro nombre"); XCTAssertEqual(edit.change, "Llamar a Marta y a Luis")
        edit.saved(as: "Otro nombre"); XCTAssertNotNil(edit.change, "it could not be kept: it is tried again")
        edit.text += " "; edit.saved(as: "Llamar a Marta y a Luis"); XCTAssertNil(edit.change, "but for a space at the end")
        edit.arrived("Llamar a Marta y a Luis hoy"); XCTAssertEqual(edit.text, "Llamar a Marta y a Luis hoy")
    }
}

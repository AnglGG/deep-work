import Observation
import XCTest
@testable import PhoneCore

@MainActor private final class Model: Observable {
    @Shown var shown = 0
    @Shown var other: Int?
}
@MainActor @Observable private final class Plain { var value = 0 }

/// Draws as SwiftUI does: what it reads is watched once, and it may draw again in the instant it is told of a change.
@MainActor private final class Screen {
    var drawn = -1, times = 0
    func draw(_ read: @escaping @MainActor () -> Int) {
        times += 1
        drawn = withObservationTracking { read() } onChange: { MainActor.assumeIsolated { self.draw(read) } }
    }
}

@MainActor final class ShownTests: XCTestCase {
    func testWhatIsDrawnIsNeverAChangeBehind() {
        let model = Model(), screen = Screen()
        screen.draw { model.shown }
        for n in [1, 2, 3] { model.shown = n; XCTAssertEqual(screen.drawn, n) }
        XCTAssertEqual(screen.times, 4, "once at first and once for each change")
        model.shown = 3; XCTAssertEqual(screen.times, 4, "the same again draws nothing")
    }
    /// The change of «Deshacer»: two values at once, one read only while the other is missing.
    func testTwoValuesAtOnce() {
        let model = Model(), screen = Screen()
        model.shown = 15; model.other = 16
        screen.draw { model.other ?? model.shown }
        model.shown = 16; model.other = nil; XCTAssertEqual(screen.drawn, 16)
        model.shown = 15; model.other = nil; XCTAssertEqual(screen.drawn, 15)
    }
    /// A gesture that writes several: whoever draws sees all of it or none, told once of each and inside the one animation.
    func testNobodySeesHalfAChange() {
        let model = Model(), screen = Screen(); var seen: [Int] = [], animations = 0
        screen.draw { seen.append(model.shown * 100 + (model.other ?? 0)); return seen.last! }
        Telling.together({ tell in animations += 1; tell() }) {
            model.shown = 1; XCTAssertEqual(model.shown, 1, "whoever writes reads it at once")
            Telling.together { model.other = 7; model.shown = 2 }
        }
        XCTAssertEqual(Set(seen), [0, 207]); XCTAssertEqual(seen.last, 207); XCTAssertEqual(animations, 1); XCTAssertLessThanOrEqual(seen.count, 3)
        Telling.together({ _ in XCTFail("nothing changed") }) { model.shown = 2 }
        struct Full: Error {}
        XCTAssertThrowsError(try Telling.together { model.shown = 3; throw Full() }); XCTAssertEqual(seen.last, 307, "what was written before failing is told too")
    }
    /// What the screen draws of the phone's model is `@Shown`, all of it.
    func testTheModelForgetsNone() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../App")
        let text = try String(contentsOf: app.appendingPathComponent("DayModel.swift"), encoding: .utf8)
        // Never drawn: the system's undo, the way to the Mac, what waits or was asked, the day a sheet goes back to, and what was there before writing.
        let hidden: Set = ["system", "connection", "lastSync", "ticking", "hiding", "came", "began", "backs", "dropped", "steps"]
        for line in text.split(separator: "\n") {
            // What is worked out from the rest is not kept, unless it only watches itself (`didSet`).
            guard line.wholeMatch(of: #/    (@?\w+(\(\w+\))? )*var .*/#) != nil, line.contains("didSet") || line.contains("willSet") || line.firstMatch(of: #/var \w+[^={]*\{/#) == nil else { continue }
            let name = String(line.firstMatch(of: #/var (\w+)/#)!.1)
            XCTAssertTrue(line.contains("@Shown ") || hidden.contains(name), "«\(name)» is not @Shown: if a view reads it, it will not be redrawn")
        }
        for file in try FileManager.default.contentsOfDirectory(at: app, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            let code = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").filter { $0.firstMatch(of: #/^\s*///#) == nil }
            XCTAssertFalse(code.contains { $0.firstMatch(of: #/@Observable\b/#) != nil }, "\(file.lastPathComponent): «@Observable» may leave a view a change behind; use «Observable» and @Shown")
        }
    }
    /// Why `@Shown` is there. If this ever fails, Swift tells after keeping the value and `@Shown` is not needed any more.
    func testObservableAloneIsAChangeBehind() {
        let model = Plain(), screen = Screen()
        screen.draw { model.value }
        model.value = 1; XCTAssertEqual(screen.drawn, 0)
    }
}

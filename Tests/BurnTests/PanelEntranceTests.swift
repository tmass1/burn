import XCTest
@testable import Burn

final class PanelEntranceTests: XCTestCase {
    typealias Timing = PanelEntrance.Timing

    func testEachAccountStartsAfterTheOneAbove() {
        let starts = (0..<5).map { Timing.account($0, of: 5) }
        for (above, below) in zip(starts, starts.dropFirst()) {
            XCTAssertGreaterThan(below, above)
        }
    }

    func testAShortListKeepsTheFullBeat() {
        XCTAssertEqual(Timing.account(1, of: 3) - Timing.account(0, of: 3), Timing.accountStep, accuracy: 0.0001)
    }

    func testALongListDoesntDrag() {
        // Twenty accounts still fit the same span as a handful.
        let last = Timing.account(19, of: 20)
        XCTAssertEqual(last, Timing.firstAccount + Timing.accountsSpan, accuracy: 0.0001)
    }

    func testASingleAccountStartsOnTime() {
        XCTAssertEqual(Timing.account(0, of: 1), Timing.firstAccount, accuracy: 0.0001)
    }

    func testEachLineStartsAfterTheOneAbove() {
        XCTAssertGreaterThan(Timing.line(1), Timing.line(0))
        XCTAssertGreaterThan(Timing.line(2), Timing.line(1))
    }

    func testTimesAddUpForEachPart() {
        let entrance = PanelEntrance(isStaged: true).after(0.2).after(0.1)
        XCTAssertEqual(entrance.start, 0.3, accuracy: 0.0001)
    }
}

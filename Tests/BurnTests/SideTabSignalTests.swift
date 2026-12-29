import XCTest
@testable import Burn

final class SideTabSignalTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func window(_ id: String = "session", used: Double, resetIn: TimeInterval = 3600) -> UsageWindow {
        UsageWindow(id: id, kind: .session, title: "Session", usedPercent: used,
                    resetsAt: now.addingTimeInterval(resetIn), windowSeconds: 5 * 3600, detail: nil)
    }

    func account(_ id: String = "a", windows: [UsageWindow], stale: Bool = false) -> AccountSnapshot {
        AccountSnapshot(id: id, providerID: .claude, label: id, subtitle: "", identity: nil, windows: windows,
                        fetchedAt: now, problem: nil, isStale: stale)
    }

    func pace(_ verdict: Pace.Verdict, rate: Double = 10, runOutIn: TimeInterval? = nil) -> Pace {
        Pace(rate: rate, runOut: runOutIn.map { now.addingTimeInterval($0) }, expectedNow: nil, verdict: verdict, shortfall: nil)
    }

    // MARK: The glow

    func testCalmWhenEverythingLasts() {
        let mood = SideTabSignal.mood(snapshots: [account(windows: [window(used: 20)])],
                                      paces: ["a": ["session": pace(.onPace)]], now: now)
        XCTAssertEqual(mood, .calm)
    }

    func testAmberWhenAnAccountJustLasts() {
        // 90 % used plus 10 points in the hour to the reset lands on 100: the panel's "just lasts".
        let mood = SideTabSignal.mood(snapshots: [account(windows: [window(used: 90)])],
                                      paces: ["a": ["session": pace(.onPace)]], now: now)
        XCTAssertEqual(mood, .close)
    }

    func testEmberWhenAnAccountRunsOutEvenIfAnotherIsCalm() {
        let mood = SideTabSignal.mood(
            snapshots: [account("calm", windows: [window(used: 10)]), account("hot", windows: [window(used: 40)])],
            paces: ["calm": ["session": pace(.onPace)], "hot": ["session": pace(.fast, runOutIn: 600)]], now: now)
        XCTAssertEqual(mood, .runningOut)
    }

    func testStaleNumbersDontGlow() {
        let mood = SideTabSignal.mood(snapshots: [account(windows: [window(used: 90)], stale: true)],
                                      paces: ["a": ["session": pace(.fast, runOutIn: 600)]], now: now)
        XCTAssertEqual(mood, .calm)
    }

    // MARK: The alert

    func testAlertWaitsUntilAWindowIsHalfUsed() {
        let early = SideTabSignal.warnings(snapshots: [account(windows: [window(used: 40)])],
                                           paces: ["a": ["session": pace(.fast, runOutIn: 600)]])
        XCTAssertTrue(early.isEmpty)
        let later = SideTabSignal.warnings(snapshots: [account(windows: [window(used: 50)])],
                                           paces: ["a": ["session": pace(.fast, runOutIn: 600)]])
        XCTAssertEqual(later.count, 1)
    }

    func testSoonestAlertComesFirst() {
        let warnings = SideTabSignal.warnings(
            snapshots: [account("later", windows: [window(used: 60)]), account("soon", windows: [window(used: 60)])],
            paces: ["later": ["session": pace(.fast, runOutIn: 3000)], "soon": ["session": pace(.fast, runOutIn: 300)]])
        XCTAssertEqual(warnings.map(\.accountID), ["soon", "later"])
    }

    func testTheNextResetPeriodCanAlertAgain() {
        let paces = ["a": ["session": pace(.fast, runOutIn: 300)]]
        let first = SideTabSignal.warnings(snapshots: [account(windows: [window(used: 60, resetIn: 3600)])], paces: paces)
        let second = SideTabSignal.warnings(snapshots: [account(windows: [window(used: 60, resetIn: 9000)])], paces: paces)
        XCTAssertNotEqual(first.first?.key, second.first?.key)
    }

    // MARK: Which displays get a tab

    /// This arrangement: a large display on the left with a MacBook against its right side, tops level.
    let external = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let macBook = CGRect(x: 2560, y: 323, width: 1728, height: 1117)

    func testLeftEdgeBelongsToTheLeftmostDisplay() {
        let y: CGFloat = 1292
        XCTAssertTrue(SideTabSignal.edgeIsFree(.left, of: external, others: [macBook], atY: y))
        XCTAssertFalse(SideTabSignal.edgeIsFree(.left, of: macBook, others: [external], atY: y))
    }

    func testRightEdgeBelongsToTheRightmostDisplay() {
        let y: CGFloat = 1292
        XCTAssertFalse(SideTabSignal.edgeIsFree(.right, of: external, others: [macBook], atY: y))
        XCTAssertTrue(SideTabSignal.edgeIsFree(.right, of: macBook, others: [external], atY: y))
    }

    func testAnEdgeIsFreeBelowWhereTheNeighborEnds() {
        // The MacBook stops at y 323, so lower down the large display's right side is a real edge.
        XCTAssertTrue(SideTabSignal.edgeIsFree(.right, of: external, others: [macBook], atY: 100))
    }

    func testASingleDisplayHasBothEdges() {
        XCTAssertTrue(SideTabSignal.edgeIsFree(.left, of: macBook, others: [], atY: 1000))
        XCTAssertTrue(SideTabSignal.edgeIsFree(.right, of: macBook, others: [], atY: 1000))
    }
}

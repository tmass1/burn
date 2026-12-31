import XCTest
@testable import Burn

final class SignInExpiryTests: XCTestCase {
    let read = Date(timeIntervalSince1970: 1_800_000_000)

    func account(_ kind: AccountProblem.Kind?, id: String = "claude:a", windows: Bool = true) -> AccountSnapshot {
        AccountSnapshot(
            id: id, providerID: .claude, label: "Personal", subtitle: "", identity: nil,
            windows: windows ? [UsageWindow(id: "session", kind: .session, title: "Session", usedPercent: 15, resetsAt: nil, windowSeconds: 18000, detail: nil)] : [],
            fetchedAt: read, problem: kind.map { AccountProblem(kind: $0, title: "", hint: "", command: nil) }, isStale: kind != nil)
    }

    func expired(_ previous: AccountSnapshot, _ current: AccountSnapshot, notified: [String: Int] = [:]) -> Int {
        Alerts.expiredSignIns(previous: [previous], current: [current], notified: notified).count
    }

    func testSpeaksOnTheSecondRefusalOnly() {
        XCTAssertEqual(expired(account(nil), account(.signedOut)), 0)
        XCTAssertEqual(expired(account(.signedOut), account(.signedOut)), 1)
    }

    func testOncePerExpiry() {
        XCTAssertEqual(expired(account(.signedOut), account(.signedOut), notified: ["claude:a": 1_800_000_000]), 0)
        // Signed in again since, and expired again: a later last read, so it counts.
        XCTAssertEqual(expired(account(.signedOut), account(.signedOut), notified: ["claude:a": 1_700_000_000]), 1)
    }

    func testOtherProblemsStayQuiet() {
        XCTAssertEqual(expired(account(.error), account(.error)), 0)
        XCTAssertEqual(expired(account(.signedOut, windows: false), account(.signedOut, windows: false)), 0)
        XCTAssertEqual(expired(account(.signedOut, id: "demo:a"), account(.signedOut, id: "demo:a")), 0)
    }

    func testAgeFollowsTheClock() {
        XCTAssertEqual(Relative.ago(read, from: read.addingTimeInterval(5.8 * 86400)), "5d ago")
        XCTAssertEqual(Relative.ago(read, from: read.addingTimeInterval(7.2 * 86400)), "7d ago")
    }
}

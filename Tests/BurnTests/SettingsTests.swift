import XCTest
@testable import Burn

final class SettingsTests: XCTestCase {
    // MARK: Where Burn is

    func testPlaceReadsTheTwoPreferences() {
        XCTAssertEqual(BurnPlace(sideTab: false, edge: .right), .menuBar)
        XCTAssertEqual(BurnPlace(sideTab: true, edge: .left), .left)
        XCTAssertEqual(BurnPlace(sideTab: true, edge: .right), .right)
    }

    @MainActor func testChoosingAPlaceSetsTheTwoPreferences() {
        let settings = Preferences.shared
        let before = settings.place
        defer { settings.place = before }
        settings.place = .right
        XCTAssertTrue(settings.sideTabEnabled)
        XCTAssertEqual(settings.sideTabEdge, .right)
        settings.place = .menuBar
        XCTAssertFalse(settings.sideTabEnabled)
        XCTAssertEqual(settings.sideTabEdge, .right, "the edge is kept for next time")
    }

    // MARK: The drawn menu bar

    private let accounts: [(id: String, provider: ProviderID)] = [("a", .claude), ("b", .claude), ("c", .codex)]

    func testRingsFollowTheChosenAndExtraAccounts() {
        XCTAssertEqual(PreviewRing.rings(accounts: accounts, primary: nil, pinned: []), [.personal])
        XCTAssertEqual(PreviewRing.rings(accounts: accounts, primary: "b", pinned: ["c", "a"]), [.studio, .chatGPT, .personal])
    }

    func testRingsIgnoreAccountsThatAreGone() {
        XCTAssertEqual(PreviewRing.rings(accounts: accounts, primary: "gone", pinned: ["gone", "c"]), [.personal, .chatGPT])
    }

    // MARK: Links

    func testSettingsLinks() {
        XCTAssertEqual(SettingsLink(tab: "usage"), .usage)
        XCTAssertEqual(SettingsLink(tab: "alerts"), .settings(.alerts))
        XCTAssertEqual(SettingsLink(tab: "accounts"), .settings(.accounts))
        XCTAssertEqual(SettingsLink(tab: "nonsense"), .settings(nil))
        XCTAssertEqual(SettingsLink(tab: nil), .settings(nil))
    }

    func testMonthlyTotal() {
        XCTAssertEqual(PlanPricing.totalLabel(270), "About $270 a month")
        XCTAssertEqual(PlanPricing.totalLabel(42.8), "About $42.80 a month")
    }
}

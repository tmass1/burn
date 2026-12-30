import XCTest
@testable import Burn

final class GoogleSignInTests: XCTestCase {
    let email = "sam@example.com"

    func card(_ kind: AccountProblem.Kind?) -> AccountSnapshot {
        AccountSnapshot(
            id: "gemini:\(email)", providerID: .gemini, label: "Gemini", subtitle: "", identity: email, windows: [],
            fetchedAt: .now, problem: kind.map { AccountProblem(kind: $0, title: "", hint: "", command: nil) })
    }

    func duplicate(_ kind: AccountProblem.Kind?, hint: String?, owned: Bool = true) -> Bool {
        SignIn.isDuplicateGoogle(email, hint: hint, shown: [card(kind)], owned: owned ? [email] : [])
    }

    func testSigningBackInIsNotADuplicate() {
        XCTAssertFalse(duplicate(.signedOut, hint: email))
        XCTAssertFalse(duplicate(.signedOut, hint: nil))   // through Add account…
        XCTAssertFalse(duplicate(.error, hint: email))     // Sign In Again…, from the row's menu
    }

    func testAddingAWorkingAccountAgainIs() {
        XCTAssertTrue(duplicate(nil, hint: nil))
        XCTAssertTrue(duplicate(nil, hint: "other@example.com"))
    }

    func testAntigravitysOwnAccountIs() {
        XCTAssertTrue(duplicate(.signedOut, hint: nil, owned: false))
    }

    func testANewAccountIsNot() {
        XCTAssertFalse(SignIn.isDuplicateGoogle("new@example.com", hint: nil, shown: [card(nil)], owned: [email]))
    }
}

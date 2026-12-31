import XCTest
@testable import Burn

@MainActor
final class LinkQueueTests: XCTestCase {
    private func links(_ hosts: String...) -> [URL] { hosts.map { URL(string: "burn://\($0)")! } }

    func testLinksBeforeLaunchWaitAndThenRunInOrder() {
        let queue = LinkQueue()
        var handled: [URL] = []
        queue.receive(links("settings?tab=accounts"))
        queue.receive(links("show", "refresh"))
        XCTAssertEqual(handled, [])
        queue.open { handled.append($0) }
        XCTAssertEqual(handled, links("settings?tab=accounts", "show", "refresh"))
    }

    func testLinksAfterLaunchRunStraightAwayAndOnlyOnce() {
        let queue = LinkQueue()
        var handled: [URL] = []
        queue.receive(links("show"))
        queue.open { handled.append($0) }
        queue.receive(links("hide"))
        XCTAssertEqual(handled, links("show", "hide"))
    }
}

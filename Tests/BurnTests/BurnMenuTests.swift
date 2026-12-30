import XCTest
@testable import Burn

final class BurnMenuTests: XCTestCase {
    @MainActor func testEveryItemHasSomethingToDo() {
        let items = BurnMenu.shared.make().items.filter { !$0.isSeparatorItem }
        XCTAssertEqual(items.first?.title, "Refresh Now")
        XCTAssertEqual(items.last?.title, "Quit Burn")
        XCTAssertEqual(items.count, 5)
        for item in items.dropLast() {
            XCTAssertTrue(item.target?.responds(to: item.action) == true, item.title)
        }
    }

    @MainActor func testTheTabsWindowTellsClicksApart() throws {
        _ = NSApplication.shared
        var heard: [String] = []
        let window = SideTabClicks(frame: NSRect(x: 0, y: 0, width: 26, height: 56),
                                   onClick: { heard.append("click") }, onRightClick: { heard.append("menu") }, onMove: {})
        // macOS only delivers clicks to a window that is up. This one draws nothing.
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        XCTAssertEqual(window.contentView?.frame.size, NSSize(width: 26, height: 56))
        func press(_ type: NSEvent.EventType, _ flags: NSEvent.ModifierFlags = []) throws {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: 13, y: 28), modifierFlags: flags, timestamp: 0,
                                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try press(.leftMouseDown)
        try press(.rightMouseDown)
        try press(.leftMouseDown, .control)
        XCTAssertEqual(heard, ["click", "menu", "menu"])
        XCTAssertFalse(window.ignoresMouseEvents)
        XCTAssertFalse(window.canBecomeKey)
    }
}

import XCTest
@testable import Burn

final class OutlookTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func window(_ title: String = "Weekly", kind: UsageWindow.Kind = .weekly, used: Double, resetIn: TimeInterval? = 36 * 3600) -> UsageWindow {
        UsageWindow(id: title.lowercased(), kind: kind, title: title, usedPercent: used,
                    resetsAt: resetIn.map { now.addingTimeInterval($0) }, windowSeconds: 604_800, detail: nil)
    }

    /// A pace that lands the window on `landing` at its reset, running out on the way if that's past 100.
    func pace(_ window: UsageWindow, landing: Double) -> Pace {
        let hours = window.resetsAt!.timeIntervalSince(now) / 3600
        let rate = (landing - window.usedPercent) / hours
        guard rate > 0 else { return Pace(rate: 0, runOut: nil, expectedNow: nil, verdict: .stalled, shortfall: nil) }
        let runOut = now.addingTimeInterval((100 - window.usedPercent) / rate * 3600)
        return Pace(rate: rate, runOut: runOut, expectedNow: nil, verdict: landing > 100 ? .fast : .onPace, shortfall: nil)
    }

    let early = Pace(rate: 0, runOut: nil, expectedNow: nil, verdict: .early, shortfall: nil)

    func account(_ windows: [UsageWindow], stale: Bool = false, problem: AccountProblem? = nil) -> AccountSnapshot {
        AccountSnapshot(id: "a", providerID: .claude, label: "A", subtitle: "", identity: nil, windows: windows,
                        fetchedAt: stale ? now.addingTimeInterval(-7 * 86400) : now, problem: problem, isStale: stale)
    }

    func verdict(_ landings: [(UsageWindow, Double)]) -> AccountVerdict {
        AccountVerdict(windows: landings.map(\.0), paces: Dictionary(uniqueKeysWithValues: landings.map { ($0.0.id, pace($0.0, landing: $0.1)) }), now: now)
    }

    // MARK: Colour

    func testColourFollowsTheLanding() {
        let w = window(used: 70)
        XCTAssertEqual(WindowOutlook(w, pace: pace(w, landing: 80), now: now).tone, .fine)
        XCTAssertEqual(WindowOutlook(w, pace: pace(w, landing: 100), now: now).tone, .warning)
        XCTAssertEqual(WindowOutlook(w, pace: pace(w, landing: 147), now: now).tone, .critical)
    }

    func testLandingAt85IsAmberAndLasts() {
        let fable = window("Fable", kind: .model, used: 33)
        XCTAssertEqual(WindowOutlook(fable, pace: pace(fable, landing: 85), now: now), .close)
        XCTAssertEqual(WindowOutlook(fable, pace: pace(fable, landing: 85), now: now).tone, .warning)
        XCTAssertEqual(verdict([(fable, 85)]).text(now: now), "Fable just lasts")
    }

    func testTheRoundedNumberDecides() {
        let w = window(used: 33)
        XCTAssertEqual(WindowOutlook(w, pace: pace(w, landing: 84.6), now: now).tone, .warning, "shown as 85")
        XCTAssertEqual(WindowOutlook(w, pace: pace(w, landing: 84.4), now: now).tone, .fine, "shown as 84")
    }

    func testWithoutAForecastTheUsedPercentDecidesAndIsNeverRedUntilItsOut() {
        for pace in [nil, early] {
            XCTAssertEqual(WindowOutlook(window(used: 84), pace: pace, now: now).tone, .fine)
            XCTAssertEqual(WindowOutlook(window(used: 85), pace: pace, now: now).tone, .warning)
            XCTAssertEqual(WindowOutlook(window(used: 99), pace: pace, now: now).tone, .warning)
            XCTAssertEqual(WindowOutlook(window(used: 100), pace: pace, now: now).tone, .critical)
        }
    }

    func testAtTheLimitIsOutEvenWhenNothingIsBurning() {
        let w = window("Session", kind: .session, used: 100)
        XCTAssertEqual(verdict([(w, 100)]).text(now: now), "Session out")
    }

    // MARK: Verdict

    func testAModelCapRunningOutBeatsALastingWeekly() {
        let weekly = window(used: 52), fable = window("Fable", kind: .model, used: 71)
        let result = verdict([(weekly, 79), (fable, 147)])
        guard case let .runsOut(w, _) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(w.title, "Fable")
        XCTAssertEqual(result.text(now: now)?.hasPrefix("Fable out in "), true)
    }

    func testTheSoonestRunOutIsNamed() {
        let session = window("Session", kind: .session, used: 60, resetIn: 4 * 3600), weekly = window(used: 80)
        guard case let .runsOut(w, _) = verdict([(weekly, 120), (session, 130)]) else { return XCTFail() }
        XCTAssertEqual(w.title, "Session")
    }

    func testTheTightestOfSeveralCloseWindowsIsNamed() {
        let session = window("Session", kind: .session, used: 44), weekly = window(used: 60)
        XCTAssertEqual(verdict([(session, 88), (weekly, 95)]).text(now: now), "Weekly just lasts")
    }

    func testFineAccountsLastAndUntouchedOnesAreIdle() {
        XCTAssertEqual(verdict([(window(used: 17), 45)]), .lasts)
        XCTAssertEqual(verdict([(window(used: 0), 0)]), .idle)
        XCTAssertEqual(AccountVerdict(windows: [window(used: 30)], paces: [:], now: now), .unknown)
    }

    func testAFullerWindowWithNoForecastYetIsStillNamed() {
        let session = window("Session", kind: .session, used: 90), weekly = window(used: 17)
        let result = AccountVerdict(windows: [session, weekly], paces: ["session": early, "weekly": pace(weekly, landing: 45)], now: now)
        XCTAssertEqual(result.text(now: now), "Session at 90%")
    }

    func testLongModelNamesAreShortened() {
        XCTAssertEqual(AccountVerdict.short("gpt-5.6-luna"), "gpt-5.6-luna")
        XCTAssertEqual(AccountVerdict.short("claude-something-long"), "claude-someth…")
    }

    func testARunOutHoursAwayDropsItsMinutes() {
        func left(_ minutes: Double) -> String { WindowOutlook.timeLeft(until: now.addingTimeInterval(minutes * 60), from: now) }
        XCTAssertEqual(left(38), "38m")
        XCTAssertEqual(left(134), "2h 14m")
        XCTAssertEqual(left(13 * 60 + 44), "14h")
        XCTAssertEqual(left(36 * 60), "1d 12h")
    }

    // MARK: Folding

    func quiet(_ landings: [(UsageWindow, Double)]) -> Bool {
        AccountFold.isQuiet(account(landings.map(\.0)), paces: Dictionary(uniqueKeysWithValues: landings.map { ($0.0.id, pace($0.0, landing: $0.1)) }), now: now)
    }

    func testBarelyUsedAccountsFold() {
        XCTAssertTrue(quiet([(window(used: 1), 1), (window("Session", kind: .session, used: 9), 20)]))
        XCTAssertFalse(quiet([(window(used: 1), 1), (window("Session", kind: .session, used: 10), 20)]))
    }

    func testQuietButAboutToRunOutStaysOpen() {
        XCTAssertFalse(quiet([(window(used: 6), 140)]))
        XCTAssertFalse(quiet([(window(used: 6), 90)]))
    }

    func testAModelCapKeepsAnAccountOpen() {
        XCTAssertFalse(quiet([(window(used: 2), 3), (window("Fable", kind: .model, used: 20), 30)]))
    }

    func testStaleAndSignedOutFoldHoweverFull() {
        let expired = AccountProblem(kind: .signedOut, title: "Session expired", hint: "")
        XCTAssertTrue(AccountFold.isQuiet(account([window(used: 95)], stale: true), paces: [:], now: now))
        XCTAssertTrue(AccountFold.isQuiet(account([window(used: 95)], problem: expired), paces: [:], now: now))
    }

    func testTheFoldedLineSaysWhatsWorthSaying() {
        XCTAssertEqual(AccountFold.summary(of: account([window(used: 15)], stale: true), now: now), "last read 7d ago")
        XCTAssertEqual(AccountFold.summary(of: account([window(used: 1)]), now: now), "1% used")
        XCTAssertNil(AccountFold.summary(of: account([window(used: 0)]), now: now))
    }

    func testATightLineDropsThePriceThenPlanPartsWhole() {
        XCTAssertEqual(AccountFold.planLines(plan: "Team · Max 5×", price: "$150/mo"), ["Team · Max 5× · $150/mo", "Team · Max 5×", "Team"])
        XCTAssertEqual(AccountFold.planLines(plan: "Plus", price: nil), ["Plus"])
        XCTAssertEqual(AccountFold.planLines(plan: "", price: "$20/mo"), ["$20/mo"])
        XCTAssertEqual(AccountFold.planLines(plan: "", price: nil), [])
    }

    @MainActor
    func testAChoiceHoldsUntilTheAccountChanges() {
        let memory = FoldMemory()
        XCTAssertFalse(memory.isOpen("a", quiet: true))
        memory.toggle("a", quiet: true)
        XCTAssertTrue(memory.isOpen("a", quiet: true))
        memory.settle(quiet: ["a": true])
        XCTAssertTrue(memory.isOpen("a", quiet: true), "a refresh that changes nothing keeps it")

        memory.settle(quiet: ["a": false])
        XCTAssertTrue(memory.isOpen("a", quiet: false))
        XCTAssertFalse(memory.isOpen("a", quiet: true), "quiet again, it folds by itself")
    }

    // MARK: Words

    func testTheTooltipIsASentence() {
        let w = window(used: 33)
        let reset = Relative.exact(w.resetsAt!, from: now)
        XCTAssertEqual(WindowOutlook.sentence(for: w, pace: pace(w, landing: 85), now: now), "33% used. At this pace, 85% by the reset, \(reset).")
        XCTAssertEqual(WindowOutlook.sentence(for: w, pace: nil, now: now), "33% used. Too soon to say where it lands. It resets \(reset).")
        XCTAssertEqual(WindowOutlook.sentence(for: w, pace: nil, staleSince: now.addingTimeInterval(-7 * 86400), now: now), "33% used when last read, 7d ago.")
        let out = WindowOutlook.sentence(for: w, pace: pace(w, landing: 147), now: now)
        XCTAssertTrue(out.hasPrefix("33% used. At this pace it runs out in 21h, before"), out)
        XCTAssertTrue(out.hasSuffix(", before it resets \(reset)."), out)
    }

    // MARK: The window

    @MainActor
    func testThePanelKeepsItsTopWhenItsHeightChanges() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let frame = NSRect(x: 100, y: 400, width: 444, height: 400)
        let taller = PanelController.resized(frame, toHeight: 500, within: screen)
        XCTAssertEqual(taller, NSRect(x: 100, y: 300, width: 444, height: 500))
        XCTAssertEqual(PanelController.resized(taller, toHeight: 400, within: screen), frame)
    }

    @MainActor
    func testThePanelStaysOnTheScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let low = NSRect(x: 100, y: 50, width: 444, height: 400)
        XCTAssertEqual(PanelController.resized(low, toHeight: 500, within: screen).minY, 8)
        XCTAssertEqual(PanelController.resized(low, toHeight: 1000, within: screen).maxY, 900)
    }
}

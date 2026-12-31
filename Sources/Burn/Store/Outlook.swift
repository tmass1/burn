import Foundation

/// Where one window is heading, for the panel. The bar, the number beside it and the account's verdict all read this,
/// so they can't disagree. The menu bar, the alerts and the side tab's glow keep their own rules (`Theme.tone`,
/// `Alerts`, `SideTabSignal`).
enum WindowOutlook: Equatable, Sendable {
    /// Already at its limit.
    case out
    /// Reaches its limit before it resets.
    case runsOut(at: Date)
    /// Lasts, but lands within `closePercent` of the limit.
    case close
    /// Nothing to forecast from yet, and already within `closePercent` of the limit.
    case high
    case lasts
    /// Nothing to forecast from yet, and plenty left.
    case unknown

    /// Landing here or above is close enough to say so.
    static let closePercent: Double = 85

    /// Compares the rounded percentages, because those are the ones on screen: a bar that says 85 is amber.
    init(_ window: UsageWindow, pace: Pace?, now: Date = .now) {
        if window.usedPercent >= 100 { self = .out; return }
        guard let landing = pace?.forecast(for: window, now: now) else {
            self = window.usedPercent.rounded() >= Self.closePercent ? .high : .unknown
            return
        }
        if landing > 100 {
            self = .runsOut(at: pace?.runOut ?? now)
        } else {
            self = landing.rounded() >= Self.closePercent ? .close : .lasts
        }
    }

    /// One scale for the bar and the verdict: red only when the window won't last.
    var tone: Theme.Tone {
        switch self {
        case .out, .runsOut: .critical
        case .close, .high: .warning
        case .lasts, .unknown: .fine
        }
    }

    /// "38m", "2h 14m", "14h", "1d 12h": a run-out is an estimate, so ten hours or more away the minutes go.
    static func timeLeft(until date: Date, from now: Date) -> String {
        let hours = (date.timeIntervalSince(now) / 3600).rounded()
        return (10..<24).contains(hours) ? "\(Int(hours))h" : Relative.countdown(to: date, from: now)
    }

    /// The bar as a sentence: "33% used. At this pace, 85% by the reset, Thu 8:00 AM."
    static func sentence(for window: UsageWindow, pace: Pace?, staleSince: Date? = nil, now: Date = .now) -> String {
        let used = "\(Int(window.usedPercent.rounded()))% used"
        if let staleSince { return "\(used) when last read, \(Relative.ago(staleSince, from: now))." }
        let reset = window.resetsAt.flatMap { $0 > now ? Relative.exact($0, from: now) : nil }
        let resets = reset.map { " It resets \($0)." } ?? ""
        switch WindowOutlook(window, pace: pace, now: now) {
        case .out:
            return "\(used).\(resets)"
        case let .runsOut(at):
            return "\(used). At this pace it runs out in \(timeLeft(until: at, from: now))" + (reset.map { ", before it resets \($0)." } ?? ".")
        case .close, .lasts:
            guard pace?.verdict != .stalled, let landing = pace?.forecast(for: window, now: now) else { return "\(used), nothing lately.\(resets)" }
            return "\(used). At this pace, \(Int(landing.rounded()))% by the reset" + (reset.map { ", \($0)." } ?? ".")
        case .high, .unknown:
            return "\(used). Too soon to say where it lands.\(resets)"
        }
    }
}

/// The verdict at the end of an account's line, from every window the panel shows: model caps count too.
enum AccountVerdict: Equatable, Sendable {
    case out(UsageWindow)
    case runsOut(UsageWindow, at: Date)
    case close(UsageWindow)
    case high(UsageWindow)
    case lasts
    /// Nothing used and nothing burning.
    case idle
    /// Too soon after launch or a reset to say.
    case unknown

    init(windows: [UsageWindow], paces: [String: Pace], now: Date = .now) {
        let all = windows.map { (window: $0, outlook: WindowOutlook($0, pace: paces[$0.id], now: now)) }

        // Already out beats about to be; of several, the one that keeps you waiting longest.
        if let worst = all.filter({ $0.outlook == .out }).max(by: { ($0.window.resetsAt ?? .distantFuture) < ($1.window.resetsAt ?? .distantFuture) }) {
            self = .out(worst.window)
            return
        }
        var soonest: (window: UsageWindow, at: Date)?
        for item in all {
            if case let .runsOut(at) = item.outlook, at < soonest?.at ?? .distantFuture { soonest = (item.window, at) }
        }
        if let soonest {
            self = .runsOut(soonest.window, at: soonest.at)
            return
        }
        func landing(_ window: UsageWindow) -> Double { paces[window.id]?.forecast(for: window, now: now) ?? window.usedPercent }
        if let tight = all.filter({ $0.outlook == .close || $0.outlook == .high }).max(by: { landing($0.window) < landing($1.window) }) {
            self = tight.outlook == .close ? .close(tight.window) : .high(tight.window)
            return
        }
        if windows.allSatisfy({ $0.usedPercent < 0.5 && (paces[$0.id]?.rate ?? 0) == 0 }) { self = .idle; return }
        self = all.contains { $0.outlook == .lasts } ? .lasts : .unknown
    }

    /// Whether this account needs attention, however little of it is used.
    var isConcern: Bool {
        switch self {
        case .out, .runsOut, .close, .high: true
        case .lasts, .idle, .unknown: false
        }
    }

    /// The words, naming the window whenever something isn't fine: "Fable out in 14h", "Session just lasts".
    func text(now: Date = .now) -> String? {
        switch self {
        case let .out(window): "\(Self.short(window.title)) out"
        case let .runsOut(window, at): "\(Self.short(window.title)) out in \(WindowOutlook.timeLeft(until: at, from: now))"
        case let .close(window): "\(Self.short(window.title)) just lasts"
        case let .high(window): "\(Self.short(window.title)) at \(Int(window.usedPercent.rounded()))%"
        case .lasts: "lasts"
        case .idle: "idle"
        case .unknown: nil
        }
    }

    /// Some model names are long enough to push the account's own name out of its line. The tooltip has the whole one.
    static func short(_ title: String) -> String {
        title.count > 14 ? title.prefix(13).trimmingCharacters(in: .whitespaces) + "…" : title
    }
}

/// Which accounts shrink to one line.
enum AccountFold {
    /// Every shown window under this much used is quiet.
    static let quietPercent: Double = 10

    /// The windows with a bar: the pooled ones, then model caps that have started to fill.
    static func shownWindows(of snapshot: AccountSnapshot) -> [UsageWindow] {
        snapshot.windows.filter { $0.kind.isPooled || ($0.kind == .model && $0.isNotable) }
    }

    static func isQuiet(_ snapshot: AccountSnapshot, paces: [String: Pace], now: Date = .now) -> Bool {
        if snapshot.isStale || snapshot.problem?.kind == .signedOut { return true }
        let shown = shownWindows(of: snapshot)
        return shown.allSatisfy { $0.usedPercent.rounded() < quietPercent }
            && !AccountVerdict(windows: shown, paces: paces, now: now).isConcern
    }

    /// The plan and price in ever shorter wordings, so a tight line drops whole parts instead of cutting one off:
    /// "Team · Max 5× · $150/mo", "Team · Max 5×", "Team".
    static func planLines(plan: String, price: String?) -> [String] {
        let separator = " · "
        var parts = plan.isEmpty ? [] : plan.components(separatedBy: separator)
        if let price { parts.append(price) }
        return stride(from: parts.count, to: 0, by: -1).map { parts.prefix($0).joined(separator: separator) }
    }

    /// What a folded account says after its name; nil when there's nothing to add.
    static func summary(of snapshot: AccountSnapshot, now: Date = .now) -> String? {
        if snapshot.isStale { return "last read \(Relative.ago(snapshot.fetchedAt, from: now))" }
        let used = Int((shownWindows(of: snapshot).map(\.usedPercent).max() ?? 0).rounded())
        return used > 0 ? "\(used)% used" : nil
    }
}

/// Accounts opened or closed by hand, for as long as Burn runs. A choice only holds while the account stays as it was:
/// once a quiet account gets busy, or a busy one goes quiet, it opens and closes by itself again.
@MainActor
@Observable
final class FoldMemory {
    static let shared = FoldMemory()

    private struct Choice: Equatable {
        var isOpen: Bool
        var wasQuiet: Bool
    }

    private var choices: [String: Choice] = [:]

    func isOpen(_ id: String, quiet: Bool) -> Bool {
        guard let choice = choices[id], choice.wasQuiet == quiet else { return !quiet }
        return choice.isOpen
    }

    func toggle(_ id: String, quiet: Bool) {
        choices[id] = Choice(isOpen: !isOpen(id, quiet: quiet), wasQuiet: quiet)
    }

    /// After every refresh: forgets the choices whose account has changed since, so they don't come back later.
    func settle(quiet: [String: Bool]) {
        let kept = choices.filter { id, choice in quiet[id].map { $0 == choice.wasQuiet } ?? true }
        if kept != choices { choices = kept }
    }
}

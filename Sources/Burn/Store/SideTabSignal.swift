import Foundation

/// Which side of the screen the tab comes out of.
enum SideTabEdge: String, CaseIterable, Sendable {
    case left, right

    var title: String { rawValue.capitalized }
}

/// What the side tab has to say, from the same numbers the panel shows.
enum SideTabSignal {
    /// The glow: nothing, amber or ember.
    enum Mood: Equatable, Sendable {
        case calm
        /// An account lands within a few points of its limit: the panel's "just lasts".
        case close
        /// An account runs out before its reset: the panel's "out in…".
        case runningOut
    }

    /// A window worth sliding the tab out for.
    struct Warning: Equatable, Sendable {
        /// Once per window per reset period, like the notifications.
        var key: String
        var accountID: String
        var providerID: ProviderID
        var windowTitle: String
        var runOut: Date
    }

    static func mood(snapshots: [AccountSnapshot], paces: [String: [String: Pace]], now: Date = .now) -> Mood {
        var mood = Mood.calm
        for (_, window, pace) in pooledWindows(snapshots, paces) {
            if pace.verdict == .fast, pace.runOut != nil { return .runningOut }
            if (pace.forecast(for: window, now: now) ?? 0) >= 95 { mood = .close }
        }
        return mood
    }

    /// Windows that run out before they reset, soonest first. Only once half used, because early in a window the
    /// rate says little; the same rule as the notification.
    static func warnings(snapshots: [AccountSnapshot], paces: [String: [String: Pace]]) -> [Warning] {
        pooledWindows(snapshots, paces)
            .compactMap { snapshot, window, pace -> Warning? in
                guard pace.verdict == .fast, window.usedPercent >= 50, let runOut = pace.runOut else { return nil }
                let period = window.resetsAt.map { String(Int($0.timeIntervalSince1970)) } ?? "none"
                return Warning(key: "\(snapshot.id)|\(window.id)|\(period)", accountID: snapshot.id,
                               providerID: snapshot.providerID, windowTitle: window.title, runOut: runOut)
            }
            .sorted { $0.runOut < $1.runOut }
    }

    private static func pooledWindows(_ snapshots: [AccountSnapshot], _ paces: [String: [String: Pace]]) -> [(AccountSnapshot, UsageWindow, Pace)] {
        snapshots.filter { !$0.isStale && $0.problem == nil }.flatMap { snapshot in
            snapshot.windows.filter(\.kind.isPooled).compactMap { window in
                paces[snapshot.id]?[window.id].map { (snapshot, window, $0) }
            }
        }
    }

    /// Whether the tab can sit on this edge of a display at this height. If another display meets it there, the
    /// pointer crosses over instead of stopping, so the tab would be easy to overshoot. The frames use the same
    /// coordinates as `NSScreen.frame`.
    static func edgeIsFree(_ edge: SideTabEdge, of frame: CGRect, others: [CGRect], atY y: CGFloat) -> Bool {
        let x = edge == .left ? frame.minX : frame.maxX
        return !others.contains { other in
            (edge == .left ? other.maxX == x : other.minX == x) && other.minY <= y && y <= other.maxY
        }
    }
}

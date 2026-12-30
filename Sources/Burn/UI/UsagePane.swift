import SwiftUI

/// The history Burn keeps, one chart per account. A report rather than a setting, so it has a window of its own.
struct UsagePane: View {
    @State private var store = UsageStore.shared
    @State private var days = 7
    @Environment(\.colorScheme) private var scheme

    /// "Claude Code did $2,100 of API-priced work in the last 30 days on these accounts."
    private var planValue: String? {
        let month = APISpend.shared.total(days: 30, snapshots: store.snapshots)
        guard month > 0 else { return nil }
        let plans = store.snapshots.filter { $0.providerID == .claude }.compactMap { Preferences.shared.monthlyCost(for: $0) }.reduce(0, +)
        var line = "Claude Code did \(APISpend.label(month)) of API-priced work in the last 30 days on these accounts"
        if plans > 0 { line += String(format: " — %.1f× what the Claude plans cost.", month / plans) } else { line += "." }
        return line
    }

    /// "API-priced $310 today   $412 · 7 d   $1,380 · 30 d" for a Claude account, from Claude Code's logs — and
    /// "· 4× typical" on the day figure when today is a surge.
    private func spendLine(for snapshot: AccountSnapshot) -> String? {
        guard snapshot.providerID == .claude else { return nil }
        let spend = APISpend.shared
        guard let week = spend.cost(for: snapshot, days: 7), let month = spend.cost(for: snapshot, days: 30) else { return nil }
        var line = "API-priced "
        if let today = spend.today(for: snapshot)[""], today.dollars >= 1 {
            line += "\(APISpend.label(today.dollars)) today"
            if let surge = spend.surges(for: [snapshot], multiple: Preferences.shared.surgeMultiple).first(where: { $0.model == nil }) {
                line += " · \(Baseline.multipleText(surge.multiple)) typical"
            }
            line += "   "
        }
        line += "\(APISpend.label(week.dollars)) · 7 d   \(APISpend.label(month.dollars)) · 30 d"
        if let cost = Preferences.shared.monthlyCost(for: snapshot), cost > 0, month.dollars > 0 {
            line += String(format: "   %.1f× the plan", month.dollars / cost)
        }
        return line
    }

    /// " · 3× usual" when the window is burning at the user's multiple of its typical busy hour.
    private func surgeSuffix(_ pace: Pace, kind: UsageWindow.Kind) -> String {
        guard Alerts.isSurging(pace, kind: kind, threshold: Preferences.shared.surgeMultiple), let multiple = pace.multiple else { return "" }
        return " · \(Baseline.multipleText(multiple)) usual"
    }

    /// The current rate and verdict of each pooled window, one muted line under the chart.
    private func paceLine(for snapshot: AccountSnapshot) -> String? {
        let paces = store.paces[snapshot.id] ?? [:]
        let parts: [String] = snapshot.windows.filter { $0.kind.isPooled }.compactMap { window in
            guard let pace = paces[window.id] else { return nil }
            switch pace.verdict {
            case .early: return nil
            case .stalled: return "\(window.title) idle"
            case .onPace: return "\(window.title) \(pace.rateText) · on pace" + surgeSuffix(pace, kind: window.kind)
            case .fast: return "\(window.title) \(pace.rateText) · out \(pace.runOut.map { Relative.clock($0) } ?? "soon")" + surgeSuffix(pace, kind: window.kind)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "   ")
    }

    var body: some View {
        let p = Palette.resolve(scheme)
        let accounts = store.visibleSnapshots
        SettingsPage {
            HStack {
                FieldLabel(text: "Show")
                Spacer()
                SegmentedWell(options: [(1, "24 hours"), (7, "7 days"), (30, "30 days"), (90, "90 days")], selection: $days)
                    .task { await APISpend.shared.scan() }
                    .frame(width: 270)
            }
            .padding(.horizontal, 2)
            if let value = planValue {
                Text(value)
                    .font(.system(size: 11))
                    .foregroundStyle(p.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
            if accounts.isEmpty {
                SettingsSection(nil) { SettingsNote("No accounts to chart yet.") }
            }
            ForEach(accounts) { snapshot in
                let samples = store.history.samples(for: snapshot.id, last: TimeInterval(days) * 86400)
                SettingsSection(nil) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            ProviderTile(provider: snapshot.providerID, size: 20)
                            Text(Preferences.shared.label(for: snapshot))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(p.ink)
                            Text(snapshot.subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(p.muted)
                                .lineLimit(1)
                            Spacer()
                            if let peak = samples.compactMap({ max($0.session ?? 0, $0.long ?? 0) }).max(), samples.count >= 3 {
                                Text("peak \(Int(peak.rounded()))%")
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(p.muted)
                            }
                        }
                        if samples.count >= 3 {
                            HistoryChart(samples: samples, range: TimeInterval(days) * 86400,
                                         shortTitle: snapshot.shortest?.title ?? "Session",
                                         longTitle: snapshot.weekly?.title ?? snapshot.windows.first { $0.kind == .monthly }?.title ?? "Weekly")
                            if let line = paceLine(for: snapshot) {
                                Text(line)
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(p.muted)
                                    .lineLimit(1)
                            }
                            if let line = spendLine(for: snapshot) {
                                Text(line)
                                    .font(.system(size: 11).monospacedDigit())
                                    .foregroundStyle(p.muted)
                                    .lineLimit(1)
                                    .help("What Claude Code's work on this account would have cost at API list prices, from its session logs — the plan-value stat.")
                            }
                        } else {
                            Text("Not enough history yet — a few polls in, a line appears here.")
                                .font(.system(size: 11))
                                .foregroundStyle(p.muted)
                                .padding(.vertical, 8)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .scrollIfTall()
    }
}

/// A pane that may outgrow the screen scrolls inside a fixed height instead.
private struct ScrollIfTall: ViewModifier {
    func body(content: Content) -> some View {
        ScrollView { content }
            .frame(maxHeight: 640)
    }
}

private extension View {
    func scrollIfTall() -> some View { modifier(ScrollIfTall()) }
}

import AppKit
import SwiftUI

/// Root of the floating panel: the wordmark, then one section per account, on frosted glass with 18 pt corners. An
/// account that opens or closes changes its height, so it reports that for the window to follow; until the window has,
/// the panel stays put at the top.
struct PanelRoot: View {
    var store: UsageStore
    var onHeight: (CGFloat) -> Void = { _ in }

    var body: some View {
        PanelView(store: store)
            .frame(width: PanelController.width)
            .fixedSize(horizontal: false, vertical: true)
            .background { GroundGlass() }
            .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous))
            .padding(1)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
            .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct PanelView: View {
    /// The space at the sides. The header's glyphs, the dividers and the bars all end on it.
    static let inset: CGFloat = 26

    var store: UsageStore

    @Environment(\.colorScheme) private var scheme
    @Environment(\.panelEntrance) private var entrance
    private var p: Palette { .resolve(scheme) }

    var body: some View {
        let cards = store.visibleSnapshots
        VStack(spacing: 0) {
            header
            if !VendorStatus.shared.trouble.isEmpty {
                vendorNotice
                    .entrance(after: PanelEntrance.Timing.legend, slide: 8)
            }
            VStack(spacing: 0) {
                if cards.isEmpty {
                    emptyState
                        .entrance(after: PanelEntrance.Timing.firstAccount)
                } else {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { index, snapshot in
                        AccountCard(snapshot: snapshot, paces: store.paces[snapshot.id] ?? [:])
                            .environment(\.panelEntrance, entrance.after(PanelEntrance.Timing.account(index, of: cards.count)))
                    }
                }
            }
            .padding(.horizontal, Self.inset)
            .padding(.bottom, 12)
        }
    }

    /// One muted line when a vendor is having an incident, so the panel explains itself before the rows do.
    private var vendorNotice: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(VendorStatus.shared.trouble, id: \.provider) { item in
                Button {
                    if let page = item.provider.statusPage?.page { NSWorkspace.shared.open(page) }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill({ if case .outage = item.condition { p.markCritical } else { p.markWarning } }())
                            .frame(width: 5, height: 5)
                        (Text("\(item.provider.vendorName): \(item.condition.title?.lowercased() ?? "incident")").foregroundStyle(p.ink)
                         + Text(item.condition.incident.map { " — \($0)" } ?? "").foregroundStyle(p.muted))
                            .font(.system(size: 11))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .help("Open \(item.provider.vendorName)'s status page")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Self.inset)
        .padding(.bottom, 12)
    }

    private var header: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            HStack(spacing: 6) {
                Wordmark(height: 17, ink: p.title)
                    .entrance(after: PanelEntrance.Timing.logo, slide: 6, scale: 0.86, anchor: .leading, curve: .pop)
                Spacer(minLength: 10)
                if let version = Updater.shared.available {
                    UpdatePill(version: version)
                        .entrance(after: PanelEntrance.Timing.legend)
                }
                HeaderButton(symbol: "arrow.clockwise",
                             help: store.lastRefresh.map { "Refresh now — updated \(Relative.ago($0, from: context.date))" } ?? "Refresh now",
                             spinning: store.isRefreshing) {
                    Task { await store.refresh(force: true) }
                }
                .entrance(after: PanelEntrance.Timing.buttons, scale: 0.8)
                HeaderButton(symbol: "chart.xyaxis.line", help: "Usage history") {
                    PanelActions.shared.hide()
                    UsageOpener.open()
                }
                .accessibilityLabel("Usage history")
                .entrance(after: PanelEntrance.Timing.buttons + 0.015, scale: 0.8)
                HeaderButton(symbol: "gearshape", help: "Settings") {
                    PanelActions.shared.hide()
                    NSApp.activate()
                    SettingsOpener.open()
                }
                .entrance(after: PanelEntrance.Timing.buttons + 0.03, scale: 0.8)
            }
            .padding(.leading, Self.inset)
            // The glyphs end on the inset; their hover squares reach past it.
            .padding(.trailing, Self.inset - 7)
            // The buttons are taller than the wordmark, which starts 24 from the top.
            .padding(.top, 18.5)
            .padding(.bottom, 12)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(p.muted)
            Text(store.isRefreshing ? "Looking for your accounts…" : "No accounts to show")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(p.ink)
            Text("Burn reads the sign-ins Claude Code, Codex and the Grok CLI already keep on this Mac.")
                .font(.system(size: 11))
                .foregroundStyle(p.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

/// Header action: a bare 14 pt glyph, muted until hovered, the control fill appearing under it.
struct HeaderButton: View {
    var symbol: String
    var help: String
    var spinning: Bool = false
    var action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        let p = Palette.resolve(scheme)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(hovering ? p.ink : p.muted)
                .frame(width: 28, height: 28)
                .background(hovering ? p.control : .clear, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(spinning ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: spinning)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help(help)
    }
}

/// "Update" in the panel's header: a scheduled check found a newer Burn while nothing of Burn's was in front.
struct UpdatePill: View {
    var version: String
    @State private var hovering = false

    var body: some View {
        Button {
            PanelActions.shared.hide()
            Updater.shared.checkForUpdates()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text("Update")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(BurnMark.ember, in: Capsule())
            .opacity(hovering ? 0.88 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Burn \(version) is available — see what's new and install it")
    }
}

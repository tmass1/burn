import SwiftUI

/// How Burn looks and where it sits, under a small drawn Mac that shows every change as it's made.
struct AppearancePane: View {
    @State private var settings = Preferences.shared
    @State private var store = UsageStore.shared

    var body: some View {
        SettingsPage {
            MiniMac(rings: PreviewRing.rings(accounts: store.snapshots.map { ($0.id, $0.providerID) },
                                             primary: settings.primaryAccountID, pinned: settings.pinnedAccountIDs),
                    showsPercent: settings.showPercentInMenuBar,
                    place: $settings.place)
            SettingsSection(nil) {
                SettingsRow("Show Burn in") {
                    SegmentedWell(options: BurnPlace.allCases.map { ($0, $0.title) }, selection: $settings.place)
                        .frame(width: 234)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Show Burn in")
                }
                .help("A ring in the menu bar, or a small tab on the edge of the screen. Rest the pointer on the tab to see every account. It glows when one is close to running out.")
                Hairline()
                SettingsRow("Theme") {
                    SegmentedWell(options: Appearance.allCases.map { ($0, $0 == .system ? "Auto" : $0.title) }, selection: $settings.appearance)
                        .frame(width: 186)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Theme")
                }
                .help("Auto matches your Mac. The menu bar ring always does, and the side tab is always dark.")
                Hairline()
                SettingsRow("Ring shows") {
                    SelectMenu(title: ringTitle, entries: ringEntries, label: "Ring shows")
                }
                // The tab has one ring and no number, so these two only mean something in the menu bar.
                if settings.place == .menuBar { menuBarRows }
            }
        }
    }

    @ViewBuilder private var menuBarRows: some View {
        Hairline()
        SettingsRow("Extra rings") {
            SelectMenu(title: pinnedTitle, entries: pinnedEntries, label: "Extra rings")
        }
        .help("Accounts that get a ring of their own beside the main one. Right-click a ring to remove it.")
        Hairline()
        SettingsRow("Show percentage") {
            SettingsSwitch("Show percentage", isOn: $settings.showPercentInMenuBar)
        }
    }

    private var pinned: [AccountSnapshot] {
        settings.pinnedAccountIDs.compactMap { id in store.snapshots.first { $0.id == id } }
    }

    private var pinnedTitle: String {
        switch pinned.count {
        case 0: "None"
        case 1: settings.label(for: pinned[0])
        default: "\(pinned.count) accounts"
        }
    }

    /// None, then every account; picking one adds or removes it, so several can be on.
    private var pinnedEntries: [SelectEntry] {
        var entries = [SelectEntry(title: "None", checked: pinned.isEmpty) { settings.pinnedAccountIDs = [] }]
        if !store.snapshots.isEmpty { entries.append(.separator) }
        for snapshot in store.snapshots {
            let isPinned = settings.pinnedAccountIDs.contains(snapshot.id)
            entries.append(SelectEntry(title: settings.label(for: snapshot) + " · " + snapshot.providerID.displayName, checked: isPinned) {
                if isPinned { settings.pinnedAccountIDs.removeAll { $0 == snapshot.id } } else { settings.pinnedAccountIDs.append(snapshot.id) }
            })
        }
        return entries
    }

    private var ringTitle: String {
        guard let id = settings.primaryAccountID, let snapshot = store.snapshots.first(where: { $0.id == id }) else {
            return "Closest to its limit"
        }
        return settings.label(for: snapshot)
    }

    private var ringEntries: [SelectEntry] {
        var entries = [SelectEntry(title: "Whichever account is closest to its limit", checked: settings.primaryAccountID == nil) {
            settings.primaryAccountID = nil
        }]
        if !store.snapshots.isEmpty { entries.append(.separator) }
        for snapshot in store.snapshots {
            entries.append(SelectEntry(title: settings.label(for: snapshot) + " · " + snapshot.providerID.displayName,
                                       checked: settings.primaryAccountID == snapshot.id) { settings.primaryAccountID = snapshot.id })
        }
        return entries
    }
}

// MARK: - Where Burn is

/// The menu bar or an edge of the screen: always exactly one, so Burn can't be hidden altogether.
enum BurnPlace: String, CaseIterable, Sendable {
    case menuBar, left, right

    init(sideTab: Bool, edge: SideTabEdge) {
        self = !sideTab ? .menuBar : edge == .left ? .left : .right
    }

    init(edge: SideTabEdge) { self.init(sideTab: true, edge: edge) }

    /// Nil in the menu bar, when the stored edge stays as it was.
    var edge: SideTabEdge? {
        switch self {
        case .menuBar: nil
        case .left: .left
        case .right: .right
        }
    }

    var title: String {
        switch self {
        case .menuBar: "Menu bar"
        case .left: "Left edge"
        case .right: "Right edge"
        }
    }
}

extension Preferences {
    /// The side tab's two stored preferences as one choice.
    var place: BurnPlace {
        get { BurnPlace(sideTab: sideTabEnabled, edge: sideTabEdge) }
        set {
            if let edge = newValue.edge { sideTabEdge = edge }
            sideTabEnabled = newValue != .menuBar
        }
    }
}

// MARK: - The small Mac

/// A ring in the drawn menu bar. The numbers are made up; the choice of rings and their glyphs are the user's own.
struct PreviewRing: Equatable {
    var provider: ProviderID
    var percent: Double

    static let personal = PreviewRing(provider: .claude, percent: 62)
    static let studio = PreviewRing(provider: .claude, percent: 24)
    static let chatGPT = PreviewRing(provider: .codex, percent: 41)

    /// The main ring, then the extra ones in the order they were added. Without a chosen account the main ring is the
    /// demo account closest to its limit.
    static func rings(accounts: [(id: String, provider: ProviderID)], primary: String?, pinned: [String]) -> [PreviewRing] {
        func ring(_ id: String) -> PreviewRing? {
            guard let index = accounts.firstIndex(where: { $0.id == id }) else { return nil }
            let provider = accounts[index].provider
            return PreviewRing(provider: provider, percent: percent(provider, nth: accounts[..<index].filter { $0.provider == provider }.count))
        }
        return [primary.flatMap(ring) ?? personal] + pinned.compactMap(ring)
    }

    /// The first two Claude accounts and ChatGPT wear the numbers of the demo accounts in the panel below them.
    private static func percent(_ provider: ProviderID, nth: Int) -> Double {
        switch provider {
        case .claude: [personal.percent, studio.percent, 37, 12][min(nth, 3)]
        case .codex: chatGPT.percent
        case .grok: 8
        case .gemini: 33
        case .cursor: 51
        case .copilot: 17
        }
    }
}

/// The picture on top of Appearance: Burn where it is now, with the chosen rings, and the panel in the chosen theme.
/// The other places it could go are dashed outlines, and buttons that move it there.
struct MiniMac: View {
    var rings: [PreviewRing]
    var showsPercent: Bool
    @Binding var place: BurnPlace

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let barHeight: CGFloat = 24
    /// What fits beside the clock.
    private static let mostRings = 6

    var body: some View {
        ZStack(alignment: place == .left ? .topLeading : .topTrailing) {
            LinearGradient(stops: [.init(color: Color(hex: "#5f7ea6"), location: 0), .init(color: Color(hex: "#36506f"), location: 0.6),
                                   .init(color: Color(hex: "#263a55"), location: 1)],
                           startPoint: UnitPoint(x: 0.35, y: 0), endPoint: UnitPoint(x: 0.65, y: 1))
                .accessibilityHidden(true)
            MiniPanel()
                .padding(.top, Self.barHeight + 6)
                .padding(place == .left ? .leading : .trailing, 34)
                .accessibilityHidden(true)
            menuBar
            HStack(spacing: 0) {
                EdgeButton(edge: .left, ring: rings.first, place: $place)
                Spacer(minLength: 0)
                EdgeButton(edge: .right, ring: rings.first, place: $place)
            }
            .padding(.top, Self.barHeight)
        }
        .frame(height: 196)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: place)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Preview")
    }

    private var menuBar: some View {
        HStack(spacing: 10) {
            if place == .menuBar {
                HStack(spacing: 10) {
                    ForEach(Array(rings.prefix(Self.mostRings).enumerated()), id: \.offset) { _, ring in
                        HStack(spacing: 4) {
                            MiniRing(ring: ring)
                            if showsPercent { Text("\(Int(ring.percent))%") }
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(menuBarDescription)
            } else {
                MenuBarButton(place: $place)
            }
            Text(verbatim: "9:41 AM")
                .accessibilityHidden(true)
        }
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .foregroundStyle(.white)
        .fixedSize()
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .frame(height: Self.barHeight)
        .background(Color(hex: "#10182499"))
    }

    private var menuBarDescription: String {
        "Menu bar with " + (rings.count == 1 ? "one ring" : "\(rings.count) rings") + (showsPercent ? " and percentages" : "")
    }
}

/// The menu bar's ring, drawn like `MenuBarIcon.ring` in the colours it has on a dark menu bar.
private struct MiniRing: View {
    var ring: PreviewRing

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.28), lineWidth: 2.2)
            Circle()
                .trim(from: 0, to: ring.percent / 100)
                .stroke(Theme.tone(forUsedPercent: ring.percent).mark(.dark), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: Theme.tileSymbol(ring.provider))
                .font(.system(size: 6, weight: .black))
        }
        .frame(width: 13, height: 13)
        .padding(1.5)
    }
}

/// The panel in miniature, in the theme Burn has now: three demo accounts.
private struct MiniPanel: View {
    @Environment(\.colorScheme) private var scheme

    private let accounts: [(name: String, ring: PreviewRing)] = [("Personal", .personal), ("Studio", .studio), ("ChatGPT", .chatGPT)]

    var body: some View {
        let p = Palette.resolve(scheme)
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        VStack(spacing: 0) {
            ForEach(accounts, id: \.name) { account in
                HStack(spacing: 6) {
                    Text(verbatim: account.name)
                        .frame(width: 50, alignment: .leading)
                    GeometryReader { geo in
                        Capsule().fill(p.track)
                        Capsule()
                            .fill(Theme.tone(forUsedPercent: account.ring.percent).mark(p))
                            .frame(width: geo.size.width * account.ring.percent / 100)
                    }
                    .frame(height: 4)
                    Text("\(Int(account.ring.percent))")
                        .monospacedDigit()
                }
                .frame(height: 22)
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(p.ink)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: 172)
        .background(p.page, in: shape)
        .overlay(shape.strokeBorder(p.rim, lineWidth: 1))
        .compositingGroup()   // one shadow for the panel, not one per word
        .shadow(color: .black.opacity(0.3), radius: 10, y: 6)
    }
}

/// The side tab's outline, open where it meets the edge of the screen.
private struct TabOutline: Shape {
    var edge: SideTabEdge

    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = 6
        let r = rect.insetBy(dx: 0, dy: 0.75)
        let screen = edge == .left ? r.minX : r.maxX, tip = edge == .left ? r.maxX - 0.75 : r.minX + 0.75
        var path = Path()
        path.move(to: CGPoint(x: screen, y: r.minY))
        path.addArc(tangent1End: CGPoint(x: tip, y: r.minY), tangent2End: CGPoint(x: tip, y: r.maxY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: tip, y: r.maxY), tangent2End: CGPoint(x: screen, y: r.maxY), radius: radius)
        path.addLine(to: CGPoint(x: screen, y: r.maxY))
        return path
    }
}

/// The gap Burn left in the small menu bar: a dashed ring that puts it back.
private struct MenuBarButton: View {
    @Binding var place: BurnPlace

    @State private var hovering = false

    var body: some View {
        Button { place = .menuBar } label: {
            Circle()
                .fill(.black.opacity(hovering ? 0.4 : 0))
                .overlay(Circle().stroke(.white.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5])))
                .frame(width: 13, height: 13)
                .padding(.horizontal, 6)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Put Burn in the menu bar")
        .accessibilityLabel("Put Burn in the menu bar")
    }
}

/// One edge of the small screen: a dashed outline where the side tab could go, or the tab itself.
private struct EdgeButton: View {
    var edge: SideTabEdge
    var ring: PreviewRing?
    @Binding var place: BurnPlace

    @State private var hovering = false

    private var isActive: Bool { place.edge == edge }

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: edge == .left ? 0 : 7, bottomLeadingRadius: edge == .left ? 0 : 7,
                                           bottomTrailingRadius: edge == .left ? 7 : 0, topTrailingRadius: edge == .left ? 7 : 0, style: .continuous)
        Button { place = BurnPlace(edge: edge) } label: {
            ZStack {
                if isActive {
                    shape.fill(.black)
                        .shadow(color: Palette.dark.markWarning.opacity(0.7), radius: 7)
                    if let ring { MiniRing(ring: ring) }
                } else {
                    shape.fill(.black.opacity(hovering ? 0.4 : 0))
                    TabOutline(edge: edge).stroke(.white.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
            .frame(width: isActive ? 20 : 10, height: 44)
            .frame(width: 30, alignment: edge == .left ? .leading : .trailing)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(isActive ? "Burn is here" : "Put Burn here")
        .accessibilityLabel("Put Burn on the \(edge.rawValue) edge")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

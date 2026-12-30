import AppKit
import SwiftUI

/// One account, as a section of the forecast. The first line says who, and gives the verdict on the right: it lasts,
/// it runs out in so long, it's idle. Each line under it is one window: solid to what is used now, hatched on to where
/// the current pace lands by the reset, then both numbers and the time left. The columns of every account line up, so
/// the panel reads as a table; hatching that reaches the end of its track means that window won't last.
///
/// An account that isn't being used folds to its first line (`AccountFold`). Clicking that line opens or closes it.
struct AccountCard: View {
    var snapshot: AccountSnapshot
    /// Rate and run-out per window id, from the store; empty for stale cards.
    var paces: [String: Pace] = [:]

    @Environment(\.colorScheme) private var scheme
    /// When this account arrives, in the side tab.
    @Environment(\.panelEntrance) private var entrance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    /// A one-line reply to a row action ("Copied claude-atlas…"), in the subtitle's place for a moment.
    @State private var notice: String?
    private var p: Palette { .resolve(scheme) }
    private var settings: Preferences { Preferences.shared }

    private var bars: [UsageWindow] { AccountFold.shownWindows(of: snapshot) }
    /// Spend and credits have no meaningful bar; they get a line of words, only when they say something.
    private var notes: [String] {
        var out: [String] = []
        if let detail = snapshot.session?.detail { out.append(detail) }
        for w in snapshot.windows where w.kind == .spend && w.isNotable {
            out.append([w.title, w.detail ?? "\(Int(w.usedPercent.rounded()))%"].joined(separator: " "))
        }
        return out
    }

    /// The room around the first line. It's part of the click target, so a folded account is one tall button.
    private struct LineInsets {
        var top: CGFloat
        var bottom: CGFloat
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            let quiet = AccountFold.isQuiet(snapshot, paces: paces, now: now)
            let isOpen = bars.isEmpty || FoldMemory.shared.isOpen(snapshot.id, quiet: quiet)
            let showsBars = isOpen && !bars.isEmpty
            let edge: CGFloat = isOpen ? 15 : 13
            VStack(alignment: .leading, spacing: 0) {
                // A little extra under the name when bars follow it.
                header(now: now, quiet: quiet, isOpen: isOpen,
                       insets: LineInsets(top: edge, bottom: showsBars ? 11 : problemNeedsLine ? 8 : edge))
                if showsBars {
                    barRows(now: now)
                        .padding(.bottom, problemNeedsLine ? 8 : edge)
                }
                if problemNeedsLine, let problem = snapshot.problem {
                    problemRow(problem)
                        .padding(.bottom, edge)
                        .entrance(after: PanelEntrance.Timing.line(bars.count), slide: 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(p.divider).frame(height: 1).drawnFromEdge() }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
        }
    }

    private func barRows(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(bars.enumerated()), id: \.element.id) { index, window in
                // Each line keeps its own time, so every window and model arrives on its own.
                barRow(window, now: now, line: entrance.after(PanelEntrance.Timing.line(index)))
                    .environment(\.panelEntrance, entrance.after(PanelEntrance.Timing.line(index)))
            }
            if !notes.isEmpty {
                Text(notes.joined(separator: " · "))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(p.muted)
                    .lineLimit(1)
                    .entrance(after: PanelEntrance.Timing.line(bars.count), slide: 8)
            }
        }
        .opacity(snapshot.isStale ? 0.55 : 1)
    }

    // MARK: - Header

    /// The line itself, and beside it the fix when there is one. The fix is a button of its own, so it stays outside
    /// the one that folds the account.
    private func header(now: Date, quiet: Bool, isOpen: Bool, insets: LineInsets) -> some View {
        HStack(spacing: 0) {
            Group {
                if bars.isEmpty {
                    headerLine(now: now, isOpen: isOpen, canFold: false, insets: insets)
                } else {
                    Button { FoldMemory.shared.toggle(snapshot.id, quiet: quiet) } label: {
                        headerLine(now: now, isOpen: isOpen, canFold: true, insets: insets)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(spokenLine(now: now, isOpen: isOpen))
                    .accessibilityValue(isOpen ? "Open" : "Folded")
                    .accessibilityHint(isOpen ? "Folds this account to one line" : "Shows this account's windows")
                }
            }
            .help(headerHelp(now: now, isOpen: isOpen))
            // The row's menu floats over the end of the line on hover, so it costs the subtitle no room the rest of the
            // time. It sits on top of the fold button, never on the fix.
            .overlay(alignment: .trailing) {
                rowMenu
                    .background(p.ground.opacity(0.92), in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                    .padding(.top, insets.top)
                    .padding(.bottom, insets.bottom)
                    .opacity(hovering ? 1 : 0)
                    .allowsHitTesting(hovering)
            }
            if let problem = snapshot.problem, hasFix(problem), !fixNeedsRoom(problem) {
                ProblemFix(problem: problem)
                    .help("\(problem.title). \(problem.hint)")
                    .padding(.leading, 8)
                    .padding(.top, insets.top)
                    .padding(.bottom, insets.bottom)
                    .entrance(after: 0.3, scale: 0.92, anchor: .trailing)
            }
        }
    }

    private func headerLine(now: Date, isOpen: Bool, canFold: Bool, insets: LineInsets) -> some View {
        HStack(spacing: 9) {
            ProviderTile(provider: snapshot.providerID, size: 18)
                .entrance(scale: 0.55, curve: .pop)
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(settings.label(for: snapshot))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(p.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
                    .entrance(after: 0.03, slide: 10)
                let subtitles = subtitles(now: now, isOpen: isOpen)
                if let shortest = subtitles.last {
                    // The fullest wording that fits whole. Only the shortest one is ever cut off, before the name gives
                    // up any room, and it goes too once there'd be only a letter or two left.
                    ViewThatFits(in: .horizontal) {
                        ForEach(subtitles, id: \.self) { Text($0).lineLimit(1) }
                        Text(shortest)
                            .lineLimit(1)
                            .frame(idealWidth: 24, alignment: .leading)
                        Color.clear.frame(width: 0, height: 0)
                    }
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(p.muted)
                    .entrance(after: 0.09, slide: 6)
                }
            }
            if canFold {
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(p.muted)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .opacity(isOpen || hovering ? 0.8 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isOpen)
                    .animation(.easeOut(duration: 0.15), value: hovering)
                    .entrance(after: 0.09)
            }
            if let surge {
                SurgeChip(text: surge.text, help: surge.help)
                    .fixedSize()
                    .entrance(after: 0.2, scale: 0.85, curve: .pop)
            }
            Spacer(minLength: 0)
            if snapshot.problem == nil, !snapshot.isStale {
                verdict(now: now)
                    // Last, once the bars have had their say. The flame inside reads the later time too.
                    .environment(\.panelEntrance, entrance.after(0.3))
                    .entrance(after: 0.3, scale: 0.92, anchor: .trailing)
            }
        }
        .frame(minHeight: 18)
        .padding(.top, insets.top)
        .padding(.bottom, insets.bottom)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func verdict(now: Date) -> some View {
        let verdict = AccountVerdict(windows: bars, paces: paces, now: now)
        let text = verdict.text(now: now) ?? ""
        switch verdict {
        case let .out(window), let .runsOut(window, _):
            VerdictLabel(symbol: "flame.fill", text: text, color: p.textCritical)
                .help(verdictHelp(window, now: now))
        case let .close(window), let .high(window):
            VerdictLabel(symbol: "hourglass", text: text, color: p.textWarning)
                .help(verdictHelp(window, now: now))
        case .lasts:
            VerdictLabel(symbol: "checkmark", text: text, color: p.textFine)
                .help("At this pace every window lasts until its reset")
        case .idle:
            Text(text)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(p.muted)
                .fixedSize()
                .help("Nothing used this period")
        case .unknown:
            EmptyView()
        }
    }

    private func verdictHelp(_ window: UsageWindow, now: Date) -> String {
        "\(window.title): \(WindowOutlook.sentence(for: window, pace: paces[window.id], now: now))"
    }

    /// Who's signed in, and whatever folding (or the week-old bars) leaves unsaid.
    private func headerHelp(now: Date, isOpen: Bool) -> String {
        var parts = [snapshot.identity ?? "", subtitleLine]
        if !isOpen { parts += notes }
        if isOpen, snapshot.isStale { parts.append("last read \(Relative.ago(snapshot.fetchedAt, from: now))") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func spokenLine(now: Date, isOpen: Bool) -> String {
        let name = settings.label(for: snapshot), provider = snapshot.providerID.displayName
        var parts = [name]
        if !name.localizedCaseInsensitiveContains(provider) { parts.append(provider) }
        if isOpen { parts.append(subtitleLine) }
        if !isOpen || snapshot.isStale, let summary = AccountFold.summary(of: snapshot, now: now) { parts.append(summary) }
        if snapshot.problem == nil, !snapshot.isStale, let verdict = AccountVerdict(windows: bars, paces: paces, now: now).text(now: now) { parts.append(verdict) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// What to do with this account, on hover: open it where it lives, or hide the row.
    private var rowMenu: some View {
        Menu {
            if Launchers.canLaunch(snapshot) {
                Button("Open Terminal with This Account") { say(Launchers.open(snapshot)) }
                Button("Copy Command") {
                    do {
                        let name = Launchers.isInstalled(snapshot) ? settings.installedLaunchers[snapshot.id]! : try Launchers.install(snapshot)
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(name, forType: .string)
                        say("Copied \(name)")
                    } catch { say((error as? Launchers.LauncherError)?.message ?? error.localizedDescription) }
                }
            } else if let app = Launchers.vendorApp(for: snapshot.providerID) {
                Button("Open \(app.name)") { if !Launchers.openVendorApp(for: snapshot.providerID) { say("\(app.name) isn't installed") } }
            }
            Divider()
            Button("Hide") { settings.hiddenAccountIDs.insert(snapshot.id) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(p.muted)
                .frame(width: 22, height: 22)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
    }

    private func say(_ message: String?) {
        guard let message else { return }
        notice = message
        Task { try? await Task.sleep(for: .seconds(4)); if notice == message { notice = nil } }
    }

    /// What the first line can say after the name, fullest first.
    private func subtitles(now: Date, isOpen: Bool) -> [String] {
        if let notice { return [notice] }
        if isOpen { return AccountFold.planLines(plan: snapshot.subtitle, price: price) }
        return AccountFold.summary(of: snapshot, now: now).map { [$0] } ?? []
    }

    private var price: String? {
        settings.monthlyCost(for: snapshot).flatMap { $0 > 0 ? PlanPricing.label($0) : nil }
    }

    /// The plan and what it costs. The tile beside the name already says which provider this is.
    private var subtitleLine: String {
        AccountFold.planLines(plan: snapshot.subtitle, price: price).first ?? ""
    }

    // MARK: - Bars

    private func barRow(_ w: UsageWindow, now: Date, line: PanelEntrance) -> some View {
        let pace = snapshot.isStale ? nil : paces[w.id]
        let outlook = WindowOutlook(w, pace: pace, now: now)
        let forecast = pace?.forecast(for: w, now: now)
        return HStack(spacing: 8) {
            FieldLabel(text: w.title)
                .frame(width: 52, alignment: .leading)
                .help(w.title)
                .entrance(slide: 8)
            ForecastBar(usedPercent: w.usedPercent, forecast: forecast, tone: snapshot.isStale ? .stale : outlook.tone)
                .entrance()
            numbers(w, outlook: outlook, forecast: forecast, line: line)
                .frame(width: 62, alignment: .trailing)
            Text(resetText(w, now: now))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(p.muted)
                .lineLimit(1)
                .frame(width: 62, alignment: .trailing)
                .entrance(after: 0.14)
        }
        .frame(height: 14)
        .contentShape(Rectangle())
        .help(WindowOutlook.sentence(for: w, pace: pace, staleSince: snapshot.isStale ? snapshot.fetchedAt : nil, now: now))
    }

    /// "18 → 21": used now, then where it lands by the reset — "out" when it gets there first, a dash until there
    /// is a pace to go on.
    private func numbers(_ w: UsageWindow, outlook: WindowOutlook, forecast: Double?, line: PanelEntrance) -> some View {
        let runsOut = !snapshot.isStale && outlook.tone == .critical
        let landing: Text = if runsOut {
            Text("out").foregroundStyle(p.textCritical).fontWeight(.semibold)
        } else if let forecast {
            Text("\(Int(forecast.rounded()))").foregroundStyle(p.muted)
        } else {
            Text("–").foregroundStyle(p.muted.opacity(0.6))
        }
        return HStack(spacing: 3) {
            // Counts up in step with the solid bar: the same start, the same curve.
            CountUp(value: !line.isStaged || line.isIn ? w.usedPercent : 0)
                .foregroundStyle(p.ink.opacity(0.85))
                .animation(line.isStaged ? line.moving(.grow, after: 0.03) : nil, value: line.isIn)
                .entrance()
            Text("→").foregroundStyle(p.muted.opacity(0.55))
                .entrance(after: 0.16)
            // Where it lands arrives as the stripes get there; "out" when they reach the end.
            landing
                .entrance(after: runsOut ? 0.46 : 0.3, scale: runsOut ? 0.8 : 1, anchor: .trailing, curve: runsOut ? .pop : .settle)
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .lineLimit(1)
    }

    /// The account's strongest surge, if any: a window at the user's multiple of its typical busy hour, or a model
    /// (or the account) at that multiple of a typical day's API work.
    private var surge: (text: String, help: String)? {
        let threshold = settings.surgeMultiple
        var best: (multiple: Double, help: String)?
        for window in snapshot.windows where window.kind.isPooled {
            guard let pace = paces[window.id], Alerts.isSurging(pace, kind: window.kind, threshold: threshold),
                  let multiple = pace.multiple, let typical = pace.typical else { continue }
            if multiple > (best?.multiple ?? 0) {
                best = (multiple, "\(window.title) at \(pace.rateText); \(Pace(rate: typical, runOut: nil, expectedNow: nil, verdict: .onPace, shortfall: nil).rateText) is typical for this account")
            }
        }
        for s in APISpend.shared.surges(for: [snapshot], multiple: threshold) where s.multiple > (best?.multiple ?? 0) {
            let what = s.model.map { "\(Alerts.modelName($0)) " } ?? ""
            best = (s.multiple, "\(what)\(APISpend.label(s.today)) of API work today; \(APISpend.label(s.typical)) is a typical day")
        }
        return best.map { ("\(Baseline.multipleText($0.multiple)) usual", $0.help) }
    }

    /// Always a countdown, so one column holds them all. The tooltip has the exact time. Old numbers whose window has
    /// since reset say nothing here: "resetting" would be a promise.
    private func resetText(_ w: UsageWindow, now: Date) -> String {
        guard let reset = w.resetsAt else { return snapshot.isStale ? "" : "—" }
        if reset <= now { return snapshot.isStale ? "" : "resetting" }
        return Relative.countdown(to: reset, from: now)
    }

    // MARK: - Problem states

    /// Whether the problem gets a line under the account, folded or not. A plain sign-out with old numbers doesn't: the
    /// button on its first line says it all, and its tooltip has the words. Anything longer, anything that isn't a
    /// sign-in, and a sign-in that's under way or failed does.
    private var problemNeedsLine: Bool {
        guard let problem = snapshot.problem else { return false }
        return bars.isEmpty || problem.kind != .signedOut || !hasFix(problem) || fixNeedsRoom(problem) || problem.hint.count > 70
    }

    private func hasFix(_ problem: AccountProblem) -> Bool { problem.action != nil || problem.command != nil }

    /// A command to copy, the authentication code field, "Finish in your browser…" and a failed attempt are too wide
    /// for the first line, so they go under the words.
    private func fixNeedsRoom(_ problem: AccountProblem) -> Bool {
        guard let action = problem.action else { return hasFix(problem) }
        guard case let .signIn(target) = action else { return false }
        return SignIn.shared.isRunning(target) || SignIn.shared.failure(for: target) != nil
    }

    private func problemRow(_ problem: AccountProblem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            (Text(problem.title).foregroundStyle(p.ink) + Text(". ").foregroundStyle(p.muted) + Text(problem.hint).foregroundStyle(p.muted))
                .font(.system(size: 11.5))
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            if fixNeedsRoom(problem) { ProblemFix(problem: problem) }
        }
    }
}

/// The verdict at the end of an account's first line: a glyph and a word or two in the colour of what it means.
struct VerdictLabel: View {
    var symbol: String
    var text: String
    var color: Color

    var body: some View {
        HStack(spacing: 3) {
            Group {
                if symbol == "flame.fill" {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .bold))
                        .flare(color)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .bold))
                }
            }
            Text(text)
                .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .fixedSize()
    }
}

/// A problem's one-step fix in the verdict's place, drawn like a verdict: a glyph and a word in the warning ink.
struct VerdictButton: View {
    var symbol: String
    var title: String
    var action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VerdictLabel(symbol: symbol, text: title, color: Palette.resolve(scheme).textWarning)
                .opacity(hovering ? 0.75 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// The fix beside a problem: a button when Burn can run it itself (a CLI sign-in, or opening the app that
/// owns the account), the command to copy when it can't — and both when the button's attempt failed.
struct ProblemFix: View {
    var problem: AccountProblem

    @Environment(\.colorScheme) private var scheme
    private var signIn: SignIn { .shared }

    var body: some View {
        let p = Palette.resolve(scheme)
        switch problem.action {
        case let .signIn(target):
            if signIn.isRunning(target) {
                if signIn.job?.awaitingCode == true {
                    CodeField()
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Finish in your browser…")
                            .font(.system(size: 11))
                            .foregroundStyle(p.muted)
                        ControlButton("Cancel") { signIn.cancel() }
                    }
                }
            } else if signIn.failure(for: target) != nil {
                HStack(spacing: 6) {
                    ControlButton("Try again") { signIn.start(target) }
                        .help(signIn.failure(for: target) ?? "")
                    CommandPill(command: target.command)
                }
            } else {
                VerdictButton(symbol: "key.fill", title: "Sign in") { signIn.start(target) }
            }
        case let .openApp(bundleID, name):
            VerdictButton(symbol: "arrow.up.forward.app", title: "Open \(name)") {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                }
            }
        case let .openLink(url, title):
            VerdictButton(symbol: "arrow.up.right", title: title) {
                if let url = URL(string: url) { NSWorkspace.shared.open(url) }
            }
        case nil:
            if let command = problem.command {
                CommandPill(command: command)
            }
        }
    }
}

/// Where the browser's authentication code goes when Claude's login ends on one instead of returning.
struct CodeField: View {
    @State private var code = ""
    private var signIn: SignIn { .shared }

    var body: some View {
        HStack(spacing: 6) {
            TextField("Paste the authentication code", text: $code)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .font(.system(size: 11, design: .monospaced))
                .onSubmit { signIn.submitCode(code); code = "" }
            ControlButton("Submit") { signIn.submitCode(code); code = "" }
            ControlButton("Cancel") { signIn.cancel() }
        }
    }
}

/// A text button on the design's control surface.
struct ControlButton: View {
    var title: String
    var action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.resolve(scheme).ink)
                .padding(.horizontal, 11)
                .frame(height: 26)
                .controlSurface(hovering: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct ProviderTile: View {
    var provider: ProviderID
    var size: CGFloat = 22

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.resolve(scheme)
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(Theme.tileColor(provider, palette: p))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: Theme.tileSymbol(provider))
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(Theme.tileSymbolColor(provider, palette: p))
            )
            .accessibilityLabel(provider.displayName)
    }
}

/// "3× usual" — this account is burning well past its own norm; the tooltip says which window or model.
struct SurgeChip: View {
    var text: String
    var help: String

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.resolve(scheme)
        HStack(spacing: 4) {
            Image(systemName: "flame.fill")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(p.markWarning)
            Text(text)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(p.textWarning)
        }
        .padding(.horizontal, 7)
        .frame(height: 18)
        .background(p.cardWarning, in: Capsule())
        .help(help)
    }
}

struct StaleBadge: View {
    var since: Date
    /// Passed in from the card's timeline: with only `since`, which never changes, SwiftUI would keep the first age it drew.
    var now: Date

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.resolve(scheme)
        HStack(spacing: 4) {
            Circle().fill(p.markWarning).frame(width: 5, height: 5)
            Text("Stale · \(Relative.ago(since, from: now))")
                .font(.system(size: 11, weight: .bold).monospacedDigit())
                .foregroundStyle(p.badgeText)
        }
        .padding(.horizontal, 7)
        .frame(height: 18)
        .background(p.badge, in: Capsule())
    }
}

/// A one-line shell command with a copy affordance, on the control surface — the fix for every sign-in problem is
/// "run this once".
struct CommandPill: View {
    var command: String

    @Environment(\.colorScheme) private var scheme
    @State private var copied = false
    @State private var hovering = false

    var body: some View {
        let p = Palette.resolve(scheme)
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
            copied = true
            Task { try? await Task.sleep(for: .seconds(1.6)); copied = false }
        } label: {
            HStack(spacing: 6) {
                Text(command)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(p.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(p.muted)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .controlSurface(hovering: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(copied ? "Copied" : "Copy command: \(command)")
    }
}

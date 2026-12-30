import AppKit
import KeyboardShortcuts
import SwiftUI

// MARK: - General

struct GeneralPane: View {
    @State private var settings = Preferences.shared
    @State private var launchAtLogin = Preferences.shared.launchAtLogin
    @State private var updater = Updater.shared
    @State private var showsCommandLine: Bool

    init(showsCommandLine: Bool = false) {
        _showsCommandLine = State(initialValue: showsCommandLine)
    }

    var body: some View {
        SettingsPage {
            SettingsSection(nil) {
                SettingsRow("Open Burn with") {
                    KeyboardShortcuts.Recorder(for: .togglePanel)
                        .controlSize(.small)
                        .accessibilityLabel("Open Burn with")
                }
                .help("Works from any app. Press it again, press Esc or click away to hide Burn.")
                Hairline()
                SettingsRow("Launch at login") {
                    SettingsSwitch("Launch at login", isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { _, new in settings.launchAtLogin = new }
                }
                Hairline()
                SettingsRow("Update automatically") {
                    SettingsSwitch("Update automatically", isOn: Binding(get: { updater.checksAutomatically }, set: { updater.setChecksAutomatically($0) }))
                }
                .help("Burn looks for a new version once a day and asks before installing it.")
            }
            SettingsSection(nil) {
                SettingsDisclosure("Command line", isExpanded: $showsCommandLine)
                if showsCommandLine { CommandLineRows() }
            }
            HStack(spacing: 12) {
                FieldLabel(text: "Burn \(Updater.version)")
                Spacer()
                ControlButton("Quit Burn") { NSApp.terminate(nil) }
                ControlButton(updater.available.map { "Update to \($0)…" } ?? "Check for updates") { updater.checkForUpdates() }
            }
            .padding(.horizontal, 2)
            .help("Build \(Updater.build)" + (updater.lastChecked.map { ". Last checked \(Relative.ago($0))." } ?? ""))
        }
    }
}

/// What the "Command line" row opens onto. Set once, so it stays folded.
private struct CommandLineRows: View {
    @State private var settings = Preferences.shared
    @State private var toolInstalled = CommandLineTool.isToolInstalled
    @State private var statuslineInstalled = CommandLineTool.isStatuslineInstalled
    @State private var message: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsRow("The burn command") {
                ControlButton(toolInstalled ? "Reinstall" : "Install") {
                    message = (try? CommandLineTool.installTool()).map { _ in "Installed. Open a new shell and run burn." } ?? "Could not write ~/.local/bin/burn."
                    toolInstalled = CommandLineTool.isToolInstalled
                }
                .accessibilityLabel(toolInstalled ? "Reinstall the burn command" : "Install the burn command")
            }
            .help("Prints what the panel knows, from any terminal. Lives at ~/.local/bin/burn.")
            Hairline()
            SettingsRow("Claude Code status line") {
                ControlButton(statuslineInstalled ? "Reinstall" : "Add") {
                    do {
                        try CommandLineTool.installStatusline()
                        message = "Added. Your own status line still runs first; Burn's segment follows it. Takes effect in new Claude Code sessions."
                    } catch {
                        message = "Could not update ~/.claude/settings.json: \(error.localizedDescription)"
                    }
                    statuslineInstalled = CommandLineTool.isStatuslineInstalled
                }
                .accessibilityLabel(statuslineInstalled ? "Reinstall the Claude Code status line" : "Add to the Claude Code status line")
            }
            .help("Adds the usage of the account a session runs as, after your own status line.")
            Hairline()
            SettingsRow("Open terminals in") {
                SelectMenu(title: settings.terminalApp.title, entries: Launchers.TerminalApp.allCases.filter(\.isInstalled).map { app in
                    SelectEntry(title: app.title, checked: settings.terminalApp == app) { settings.terminalApp = app }
                }, label: "Open terminals in")
            }
            if let message { SettingsNote(message) }
        }
        .background(Palette.resolve(scheme).inset)
    }
}

/// Parked, and used nowhere: "Check usage every" and "Show vendor status" lost their rows in the redesign, but both
/// preferences still work and keep their stored values. To bring the rows back, add this line to `GeneralPane`'s page:
///
///     SettingsSection(nil) { ParkedSettingsRows() }
struct ParkedSettingsRows: View {
    @State private var settings = Preferences.shared

    private let intervals: [(seconds: Int, title: String)] = [
        (60, "1 minute"), (180, "3 minutes"), (300, "5 minutes"), (600, "10 minutes"),
    ]

    var body: some View {
        SettingsRow("Check usage every") {
            SelectMenu(
                title: intervals.first { $0.seconds == settings.pollIntervalSeconds }?.title ?? "\(settings.pollIntervalSeconds) s",
                entries: intervals.map { interval in
                    SelectEntry(title: interval.title, checked: interval.seconds == settings.pollIntervalSeconds) {
                        settings.pollIntervalSeconds = interval.seconds
                    }
                }, label: "Check usage every")
        }
        Hairline()
        SettingsRow("Show vendor status") {
            SettingsSwitch("Show vendor status", isOn: $settings.showVendorStatus)
        }
    }
}

// MARK: - Accounts

struct AccountsPane: View {
    @State private var store = UsageStore.shared
    @State private var addingClaude = false
    @State private var addingGemini = false
    private var signIn: SignIn { .shared }

    var body: some View {
        SettingsPage {
            SettingsSection(nil) {
                if store.snapshots.isEmpty {
                    SettingsNote("No accounts found yet.")
                }
                ForEach(Array(store.snapshots.enumerated()), id: \.element.id) { index, snapshot in
                    if index > 0 { Hairline() }
                    AccountRow(snapshot: snapshot)
                }
                if let job = signIn.job {
                    Hairline()
                    SignInRow(job: job)
                }
            }
            HStack(spacing: 12) {
                SelectMenu(title: "Add account…", entries: addEntries)
                    .disabled(signIn.isRunning)
                    .help("ChatGPT, Cursor and Copilot show up by themselves, from their own apps and command-line tools.")
                Spacer()
                if let total = monthlyTotal {
                    FieldLabel(text: total.text)
                        .help(total.isGuess ? "List prices, guessed from plan names. Set the real figure from an account's ⋯ menu." : "From the costs you set.")
                }
            }
            .padding(.horizontal, 2)
        }
        .sheet(isPresented: $addingClaude) {
            AddClaudeSheet { email in
                signIn.start(.claude(profile: ClaudeProfiles.nextDirectory().path), email: email)
            }
        }
        .sheet(isPresented: $addingGemini) {
            AddGeminiSheet { email in
                signIn.start(.gemini(hint: nil), email: email)
            }
        }
    }

    /// "About $260 a month", and whether any of it is still a guess.
    private var monthlyTotal: (text: String, isGuess: Bool)? {
        let settings = Preferences.shared
        let costs = store.snapshots.compactMap { snapshot in settings.monthlyCost(for: snapshot).map { (snapshot, $0) } }.filter { $0.1 > 0 }
        guard !costs.isEmpty else { return nil }
        return (PlanPricing.totalLabel(costs.reduce(0) { $0 + $1.1 }), costs.contains { settings.isCostEstimated($0.0) })
    }

    /// New sign-ins first; then, when any account has been removed, a way to have it back.
    private var addEntries: [SelectEntry] {
        let settings = Preferences.shared
        var entries = [
            SelectEntry(title: "Claude…") { addingClaude = true },
            SelectEntry(title: "Grok…") {
                settings.restore(key: ProviderID.grok.rawValue)
                signIn.start(.grok)
            },
            SelectEntry(title: "Gemini…") { addingGemini = true },
        ]
        let removed = settings.removedAccountKeys.sorted { (settings.removedAccountLabels[$0] ?? $0) < (settings.removedAccountLabels[$1] ?? $1) }
        if !removed.isEmpty {
            entries.append(.separator)
            for key in removed {
                let name = settings.removedAccountLabels[key] ?? ProviderID(rawValue: key)?.displayName ?? key
                entries.append(SelectEntry(title: "Show \(name) again") { store.restore(key: key) })
            }
        }
        return entries
    }
}

// MARK: - Settings layout, on the panel's tokens

/// A pane: sections stacked on the window's slate glass, one width.
struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            content
        }
        .padding(16)
        .frame(width: 460, alignment: .leading)
    }
}

/// A titled card of rows.
struct SettingsSection<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    init(_ title: String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        let p = Palette.resolve(scheme)
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                FieldLabel(text: title)
                    .padding(.leading, 2)
            }
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(p.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(p.divider, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// One setting: its name on the left, its control on the right.
struct SettingsRow<Control: View>: View {
    var label: String
    @ViewBuilder var control: Control
    @Environment(\.colorScheme) private var scheme

    init(_ label: String, @ViewBuilder control: () -> Control) {
        self.label = label
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(Palette.resolve(scheme).ink)
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 38)
        .contentShape(Rectangle())
    }
}

/// The small switch every setting uses; its title is for VoiceOver.
struct SettingsSwitch: View {
    var title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Toggle(title, isOn: $isOn)
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.small)
    }
}

/// A row that opens in place onto more rows.
struct SettingsDisclosure: View {
    var title: String
    @Binding var isExpanded: Bool

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ title: String, isExpanded: Binding<Bool>) {
        self.title = title
        _isExpanded = isExpanded
    }

    var body: some View {
        let p = Palette.resolve(scheme)
        Button { isExpanded.toggle() } label: {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 12, weight: isExpanded ? .semibold : .regular))
                    .foregroundStyle(p.ink)
                Spacer(minLength: 12)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(p.muted)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isExpanded)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
    }
}

/// A line under a card's rows: what an action just did, or why the card is empty.
struct SettingsNote: View {
    var text: String
    @Environment(\.colorScheme) private var scheme

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Palette.resolve(scheme).muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.top, -2)
            .padding(.bottom, 10)
    }
}

struct Hairline: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Palette.resolve(scheme).divider
            .frame(height: 1)
            .padding(.leading, 12)
    }
}

// MARK: - Accounts

/// One account: who it is, on which plan, and what can be done to it. Its status takes the plan's place only while it
/// isn't live; who is signed in there is a tooltip.
struct AccountRow: View {
    var snapshot: AccountSnapshot

    @State private var settings = Preferences.shared
    @State private var renaming = false
    @State private var draft = ""
    @State private var pricing = false
    @State private var costDraft = ""
    @State private var confirmingRemoval = false
    @State private var hoveringMenu = false
    @State private var launchNotice: String?
    @Environment(\.colorScheme) private var scheme
    private var signIn: SignIn { .shared }

    private var profile: ClaudeProfiles.Profile? { ClaudeProfiles.profile(matching: snapshot) }
    private var geminiAccount: GeminiAccounts.Account? { GeminiAccounts.account(matching: snapshot) }

    /// A sign-in Burn can run for this row: the card's own fix when it has one, else the profile we know.
    private var loginTarget: LoginTarget? {
        if case let .signIn(target)? = snapshot.problem?.action { return target }
        switch snapshot.providerID {
        case .grok: return .grok
        case .claude:
            if let profile { return .claude(profile: profile.path) }
            return KnownAccounts.load()[ClaudeProvider.defaultService]?.id == snapshot.id ? .claude(profile: nil) : nil
        case .gemini: return geminiAccount.map { .gemini(hint: $0.email) }
        case .codex, .cursor, .copilot: return nil
        }
    }

    /// What removing does depends on who owns the sign-in: a profile Burn made is signed out and deleted; anything
    /// else is simply forgotten here, and its CLI or app keeps its own sign-in.
    private var removalMessage: String {
        if let profile {
            return "Signs Claude Code out of \(profile.displayPath) and deletes that folder. The account itself is untouched."
        }
        if geminiAccount != nil {
            return "Signs this Google account out of Burn and forgets it. The account itself is untouched."
        }
        let owner: String
        switch snapshot.providerID {
        case .claude: owner = "Claude Code"
        case .codex: owner = "the ChatGPT app"
        case .grok: owner = "the Grok CLI"
        case .gemini: owner = "the Gemini CLI"
        case .cursor: owner = "the Cursor app"
        case .copilot: owner = "the GitHub CLI"
        }
        return "Burn stops showing and checking this account. Its sign-in stays as it is in \(owner) — switch accounts there if that's what you're after. Add account… can bring it back."
    }

    /// The tooltip: who is signed in, what went wrong if something did, and where Burn keeps that sign-in.
    private var details: String {
        var parts = [snapshot.identity].compactMap { $0 }
        if let problem = snapshot.problem, problem.kind == .error, !problem.hint.isEmpty { parts.append(problem.hint) }
        if let profile { parts.append(profile.displayPath) }
        if Launchers.isInstalled(snapshot), let name = settings.installedLaunchers[snapshot.id] { parts.append(name) }
        return parts.joined(separator: "\n")
    }

    private var isShown: Bool { !settings.hiddenAccountIDs.contains(snapshot.id) }

    /// "$150/mo", or "free" for a plan that costs nothing. The tooltip says when it is Burn's guess.
    private var costLabel: String? {
        guard let cost = settings.monthlyCost(for: snapshot) else { return nil }
        if cost == 0 { return "free" }
        return PlanPricing.label(cost)
    }

    private static func installedNotice(_ name: String) -> String {
        Launchers.binOnPath ? "Installed. Open a new shell and run \(name)." : "Installed in ~/.local/bin. If your shell can't find \(name), add that folder to your PATH."
    }

    var body: some View {
        let p = Palette.resolve(scheme)
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                ProviderTile(provider: snapshot.providerID, size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(settings.label(for: snapshot))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(p.ink)
                        .lineLimit(1)
                    if snapshot.problem != nil || snapshot.isStale {
                        StatusLabel(snapshot: snapshot)
                    } else if !snapshot.subtitle.isEmpty {
                        Text(snapshot.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(p.muted)
                            .lineLimit(1)
                    }
                    if let launchNotice {
                        Text(launchNotice)
                            .font(.system(size: 11))
                            .foregroundStyle(p.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 10)
            }
            .opacity(isShown ? 1 : 0.42)
            .contentShape(Rectangle())
            .help(details)
            if snapshot.problem?.kind == .signedOut, let target = loginTarget {
                ControlButton("Sign in") { signIn.start(target) }
                    .disabled(signIn.isRunning)
                    .accessibilityLabel("Sign in to \(settings.label(for: snapshot))")
            } else {
                if let costLabel {
                    Text(costLabel)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(p.muted)
                        .opacity(isShown ? 1 : 0.42)
                        .help(settings.isCostEstimated(snapshot) ? "Burn's guess from the plan name. Set the real figure from the ⋯ menu." : "Set by you")
                }
                SettingsSwitch("Show \(settings.label(for: snapshot))", isOn: Binding(
                    get: { isShown },
                    set: { shown in
                        if shown { settings.hiddenAccountIDs.remove(snapshot.id) } else { settings.hiddenAccountIDs.insert(snapshot.id) }
                    }))
                    .help(isShown ? "Shown in the panel" : "Hidden from the panel")
            }
            Menu {
                Button("Rename…") {
                    draft = settings.customLabels[snapshot.id] ?? ""
                    renaming = true
                }
                Button("Monthly Cost…") {
                    costDraft = settings.monthlyCosts[snapshot.id].map { $0 == $0.rounded() ? String(format: "%.0f", $0) : String(format: "%.2f", $0) } ?? ""
                    pricing = true
                }
                if let target = loginTarget {
                    Button(snapshot.problem?.kind == .signedOut ? "Sign In…" : "Sign In Again…") { signIn.start(target) }
                        .disabled(signIn.isRunning)
                }
                if let profile {
                    Button("Show Profile in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: profile.path)])
                    }
                }
                if Launchers.canLaunch(snapshot) {
                    Divider()
                    Button("Open Terminal with This Account") { launchNotice = Launchers.open(snapshot) }
                    if Launchers.isInstalled(snapshot) {
                        Button("Remove `\(Launchers.command(for: snapshot))` Command") { Launchers.remove(snapshot); launchNotice = nil }
                    } else {
                        Button("Install `\(Launchers.command(for: snapshot))` Command") {
                            do { launchNotice = Self.installedNotice(try Launchers.install(snapshot)) } catch { launchNotice = (error as? Launchers.LauncherError)?.message ?? error.localizedDescription }
                        }
                    }
                } else if let app = Launchers.vendorApp(for: snapshot.providerID) {
                    Divider()
                    Button("Open \(app.name)") { _ = Launchers.openVendorApp(for: snapshot.providerID) }
                }
                Divider()
                Button("Remove Account…", role: .destructive) { confirmingRemoval = true }
                    .disabled(signIn.isRunning)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(hoveringMenu ? p.ink : p.muted)
                    .frame(width: 26, height: 26)
                    .background(hoveringMenu ? p.control : .clear, in: RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .onHover { hoveringMenu = $0 }
            .help("More")
            .accessibilityLabel("More for \(settings.label(for: snapshot))")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .alert("Rename \(snapshot.label)", isPresented: $renaming) {
            TextField("Name", text: $draft)
            Button("Save") {
                let trimmed = draft.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { settings.customLabels.removeValue(forKey: snapshot.id) } else { settings.customLabels[snapshot.id] = trimmed }
                if Launchers.isInstalled(snapshot) { try? Launchers.install(snapshot) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Shown on the card and in the menu bar. Leave it empty to go back to “\(snapshot.label)”.")
        }
        .alert("Monthly cost of \(settings.label(for: snapshot))", isPresented: $pricing) {
            TextField("Dollars a month", text: $costDraft)
            Button("Save") {
                let cleaned = costDraft.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
                if let value = Double(cleaned), value >= 0 { settings.monthlyCosts[snapshot.id] = value } else { settings.monthlyCosts.removeValue(forKey: snapshot.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(PlanPricing.estimate(for: snapshot).map { "Burn's guess from the plan name is \(PlanPricing.label($0)). Leave it empty to go back to that." } ?? "What this plan costs you a month.")
        }
        .confirmationDialog("Remove \(settings.label(for: snapshot))?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let profile {
                    Task { await signIn.removeProfile(profile) }
                } else if let geminiAccount {
                    Task { await signIn.removeGemini(geminiAccount) }
                } else {
                    UsageStore.shared.forget(snapshot)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removalMessage)
        }
    }
}

struct StatusLabel: View {
    var snapshot: AccountSnapshot
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.resolve(scheme)
        let (text, color) = status(p)
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(p.muted)
                .lineLimit(1)
        }
    }

    private func status(_ p: Palette) -> (String, Color) {
        if let problem = snapshot.problem {
            switch problem.kind {
            case .signedOut: return ("Signed out", p.markWarning)
            case .throttled: return ("Rate limited", p.markWarning)
            case .error: return (problem.title.isEmpty ? "Error" : problem.title, p.markCritical)
            }
        }
        if snapshot.isStale { return ("Stale · \(Relative.ago(snapshot.fetchedAt))", p.markWarning) }
        return ("Live", p.markFine)
    }
}

/// A sign-in in flight, or how it ended, with the CLI's own output a click away.
struct SignInRow: View {
    var job: SignIn.Job

    @State private var showOutput = false
    @State private var code = ""
    @Environment(\.colorScheme) private var scheme
    private var signIn: SignIn { .shared }

    var body: some View {
        let p = Palette.resolve(scheme)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                switch job.status {
                case .running:
                    ProgressView().controlSize(.small)
                    Text("Signing in to \(job.target.providerID.displayName) — finish in your browser.")
                        .foregroundStyle(p.ink)
                case let .succeeded(message):
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(p.markFine)
                    Text(message).foregroundStyle(p.ink)
                case let .failed(message):
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(p.markWarning)
                    Text(message).foregroundStyle(p.ink).lineLimit(2)
                case let .duplicate(message):
                    Image(systemName: "person.crop.circle.badge.xmark").foregroundStyle(p.markWarning)
                    Text(message).foregroundStyle(p.ink).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if job.status == .running {
                    ControlButton("Cancel") { signIn.cancel() }
                } else {
                    ControlButton("Done") { signIn.dismiss() }
                }
            }
            .font(.system(size: 12))
            if job.status == .running, job.awaitingCode {
                HStack(spacing: 6) {
                    TextField("Paste the authentication code the browser showed", text: $code)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .font(.system(size: 11, design: .monospaced))
                        .onSubmit { signIn.submitCode(code); code = "" }
                    ControlButton("Submit") { signIn.submitCode(code); code = "" }
                }
            }
            if job.status == .running, let url = job.loginURL {
                HStack(spacing: 6) {
                    Text("Browser signed in to the wrong account?")
                    ControlButton("Copy sign-in link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.absoluteString, forType: .string)
                    }
                    Text("and paste it into a private window.")
                }
                .font(.system(size: 11))
                .foregroundStyle(p.muted)
            }
            if case .failed = job.status {
                HStack(spacing: 6) {
                    Text("Or run it yourself:")
                        .font(.system(size: 11))
                        .foregroundStyle(p.muted)
                    CommandPill(command: job.target.command)
                }
            }
            if !job.output.isEmpty {
                DisclosureGroup(isExpanded: $showOutput) {
                    ScrollView {
                        Text(job.output)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(p.muted)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 120)
                } label: {
                    Text("CLI output")
                        .font(.system(size: 11))
                        .foregroundStyle(p.muted)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

/// Google's sign-in, run by Burn: the browser opens Google's account chooser, and the account lands here.
struct AddGeminiSheet: View {
    var start: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var email = ""

    var body: some View {
        let p = Palette.resolve(scheme)
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a Gemini account")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(p.title)
            Text("Your browser will open Google's account chooser; pick the account and allow access. Burn keeps the sign-in itself. Google now meters Gemini for individuals through Antigravity, so Burn signs in as Antigravity does and shows its Gemini session and weekly pools (Antigravity must be installed — it is).")
                .font(.system(size: 12))
                .foregroundStyle(p.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text("Email")
                    .font(.system(size: 12))
                    .foregroundStyle(p.ink)
                TextField("optional — pre-selects the account", text: $email)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .onSubmit(open)
            }
            HStack(spacing: 8) {
                Spacer()
                ControlButton("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                ControlButton("Open Browser", action: open)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(p.page)
    }

    private func open() {
        start(email)
        dismiss()
    }
}

/// What to expect before the browser opens — claude.ai signs in whoever the browser already is, which is exactly
/// the wrong account when you are adding a second one.
struct AddClaudeSheet: View {
    var start: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var email = ""

    var body: some View {
        let p = Palette.resolve(scheme)
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a Claude account")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(p.title)
            Text("Your browser will open claude.ai and you sign in there — the account doesn't need to be signed in anywhere else; Burn keeps this sign-in in a profile of its own. If the browser ends on an *authentication code* instead of returning here, paste it into the field that appears in the Accounts list. One catch: claude.ai signs in whichever account the browser already has a session for — to add a different account, sign out at claude.ai first, or paste the copied sign-in link into a private window.")
                .font(.system(size: 12))
                .foregroundStyle(p.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text("Email")
                    .font(.system(size: 12))
                    .foregroundStyle(p.ink)
                TextField("optional — pre-fills the sign-in page", text: $email)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .onSubmit(open)
            }
            HStack(spacing: 8) {
                Spacer()
                ControlButton("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                ControlButton("Open Browser", action: open)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(p.page)
    }

    private func open() {
        start(email)
        dismiss()
    }
}

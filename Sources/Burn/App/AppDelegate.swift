import AppKit
import KeyboardShortcuts

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: PanelController!
    private var statusItem: StatusItemController!
    private let links = LinkQueue()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Migration.runIfNeeded()
        NSApp.setActivationPolicy(.accessory)
        Preferences.shared.apply()

        let store = UsageStore.shared
        panel = PanelController(store: store)
        statusItem = StatusItemController(store: store, panel: panel)
        SideTabs.shared.start()

        KeyboardShortcuts.onKeyUp(for: .togglePanel) { [weak self] in
            self?.panel.toggle(anchor: .screenTop)
        }
        Log.write("launched; hotkey = \(KeyboardShortcuts.getShortcut(for: .togglePanel).map(String.init(describing:)) ?? "none")")

        // Coming back from sleep, the windows have moved on; don't show numbers from before the lid closed.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in store.refreshIfStale(olderThan: 0) }
        }

        Alerts.shared.start()
        Updater.shared.start()
        VendorStatus.shared.start()
        APISpend.shared.start()
        store.start()
        links.open { [weak self] in self?.open(link: $0) }
    }

    /// `burn://toggle`, `burn://show`, `burn://hide`, `burn://refresh`, `burn://update`, `burn://settings[?tab=accounts]`
    /// (`tab=usage` opens the usage window) — for Shortcuts and scripts.
    /// `burn://capture?path=/tmp/panel.png[&target=menubar|settings|front|sidetab]` writes a PNG of the panel (or that window); `burn://demo` fills it with fixture
    /// accounts (every state at once) for design work; `burn://live` goes back to real data. `burn://sidetab?state=open|rest|peek`
    /// holds the side tab in that state for design work.
    func application(_ application: NSApplication, open urls: [URL]) {
        links.receive(urls)
    }

    private func open(link url: URL) {
        Log.write("url: \(url.absoluteString)")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        switch url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) {
        case "toggle": panel.toggle(anchor: .screenTop)
        case "show": panel.show(anchor: .screenTop)
        case "hide": panel.hide()
        case "refresh": Task { await UsageStore.shared.refresh(force: true) }
        case "update": panel.hide(); Updater.shared.checkForUpdates()
        case "demo": UsageStore.shared.loadDemo(calm: query.contains { $0.name == "calm" }); panel.show(anchor: .screenTop)
        case "live": UsageStore.shared.leaveDemo()
        case "settings":
            panel.hide()
            NSApp.activate()
            switch SettingsLink(tab: query.first { $0.name == "tab" }?.value) {
            case let .settings(tab): SettingsOpener.open(tab: tab)
            case .usage: UsageOpener.open()
            }
        case "sidetab":
            if let state = query.first(where: { $0.name == "state" })?.value { SideTabs.shared.review(state: state) }
        case "alerts":
            if query.contains(where: { $0.name == "test" }) { Alerts.shared.deliverSample() }
        case "appearance":
            let mode = query.first { $0.name == "mode" }?.value ?? "system"
            panel.setAppearance(mode == "dark" ? .darkAqua : mode == "light" ? .aqua : nil)
        case "capture":
            let path = query.first { $0.name == "path" }?.value
                ?? UsageStore.supportDirectory.appendingPathComponent("capture.png").path
            let target = query.first { $0.name == "target" }?.value ?? "panel"
            PanelController.preferBuiltInScreen = query.contains { $0.name == "screen" && $0.value == "builtin" }
            if PanelController.preferBuiltInScreen, target == "panel" { panel.hide() }  // re-shown on that screen by the capture
            // Design review: a taller settings window shows the whole form at once instead of scrolling.
            if target == "settings", let height = query.first(where: { $0.name == "height" })?.value.flatMap(Double.init),
               let window = SettingsOpener.window {
                window.setContentSize(NSSize(width: window.frame.width, height: height))
            }
            let burst = query.first { $0.name == "burst" }?.value.flatMap(Int.init) ?? 1
            panel.capture(to: URL(fileURLWithPath: path), target: target, burst: burst)
        default: break
        }
    }

    /// Opening Burn while it's already running shows Settings: a way in for anyone who can't find the ring or the tab.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        Log.write("reopened")
        PanelActions.shared.hide()
        SettingsOpener.open()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

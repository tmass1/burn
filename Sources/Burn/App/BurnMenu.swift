import AppKit

/// The right-click menu, the same one from the menu-bar ring and from the side tab.
@MainActor
final class BurnMenu: NSObject {
    static let shared = BurnMenu()

    /// `account` is the extra ring that was clicked, which can be removed from here.
    func make(unpinning account: String? = nil) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r").target = self
        if let account, Preferences.shared.pinnedAccountIDs.contains(account) {
            let label = UsageStore.shared.snapshots.first { $0.id == account }.map { Preferences.shared.label(for: $0) } ?? "this account"
            let unpin = menu.addItem(withTitle: "Unpin \(label)", action: #selector(unpin(_:)), keyEquivalent: "")
            unpin.target = self
            unpin.representedObject = account
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        let update = menu.addItem(withTitle: Updater.shared.available.map { "Update to Burn \($0)…" } ?? "Check for Updates…",
                                  action: #selector(checkForUpdates), keyEquivalent: "")
        update.target = self
        let login = menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = Preferences.shared.launchAtLogin ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Burn", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func refreshNow() { Task { await UsageStore.shared.refresh(force: true) } }
    @objc private func unpin(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        Preferences.shared.pinnedAccountIDs.removeAll { $0 == id }
    }
    @objc private func toggleLaunchAtLogin() { Preferences.shared.launchAtLogin.toggle() }
    // Both close the panel or the open tab first, so their windows don't come up behind it.
    @objc private func checkForUpdates() {
        PanelActions.shared.hide()
        Updater.shared.checkForUpdates()
    }
    @objc private func openSettings() {
        PanelActions.shared.hide()
        NSApp.activate()
        SettingsOpener.open()
    }
}

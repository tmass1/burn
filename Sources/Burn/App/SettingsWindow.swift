import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable {
    case general, appearance, alerts, accounts

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .alerts: "Alerts"
        case .accounts: "Accounts"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "circle.lefthalf.filled"
        case .alerts: "bell"
        case .accounts: "person.2"
        }
    }

    @MainActor @ViewBuilder var pane: some View {
        switch self {
        case .general: GeneralPane()
        case .appearance: AppearancePane()
        case .alerts: AlertsPane()
        case .accounts: AccountsPane()
        }
    }
}

/// Where `burn://settings?tab=…` leads. Usage was a settings tab once, so its link still works.
enum SettingsLink: Equatable {
    case settings(SettingsTab?)
    case usage

    init(tab: String?) {
        self = tab == "usage" ? .usage : .settings(tab.flatMap(SettingsTab.init(rawValue:)))
    }
}

/// One settings window with System-Settings-style toolbar tabs. Hosted by AppKit so it behaves the same whether
/// opened from the panel, the status-item menu, or `burn://settings`, and so the window can resize per pane.
@MainActor
enum SettingsOpener {
    static let windowIdentifier = NSUserInterfaceItemIdentifier("settings")
    private static var controller: NSWindowController?
    private static var tabs: SettingsTabController?

    static var window: NSWindow? { controller?.window }

    static func open(tab: SettingsTab? = nil) {
        if controller == nil {
            let tabController = SettingsTabController()
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 320),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered, defer: false)
            window.identifier = windowIdentifier
            window.toolbarStyle = .preference
            window.contentViewController = tabController
            window.wearSettingsPage(radius: 26)
            window.isReleasedWhenClosed = false
            window.center()
            controller = NSWindowController(window: window)
            tabs = tabController
        }
        NSApp.activate()
        controller?.showWindow(nil)
        controller?.window?.makeKeyAndOrderFront(nil)
        // After the window is up: a selection made before it appears is lost.
        if let tab, let index = SettingsTab.allCases.firstIndex(of: tab) {
            tabs?.selectedTabViewItemIndex = index
        }
        Log.write("settings window shown: tab=\(tabs.map { SettingsTab.allCases[$0.selectedTabViewItemIndex].rawValue } ?? "?")")
    }
}

private extension NSWindow {
    /// The panel's slate glass, up through the title bar. `radius` is the window's own corner, which macOS draws
    /// larger when there is a toolbar. Call it once the content is in place.
    func wearSettingsPage(radius: CGFloat) {
        titlebarAppearsTransparent = true
        WindowGround.install(in: self, radius: radius)
    }
}

/// The usage history, opened from the panel's chart button. As tall as its charts, up to a height where they scroll.
@MainActor
enum UsageOpener {
    private static var controller: NSWindowController?

    static func open() {
        if controller == nil {
            let hosting = NSHostingController(rootView: UsagePane())
            hosting.sizingOptions = [.preferredContentSize]
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 480),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered, defer: false)
            window.identifier = NSUserInterfaceItemIdentifier("usage")
            window.title = "Usage"
            window.contentViewController = hosting
            window.wearSettingsPage(radius: 16)
            window.isReleasedWhenClosed = false
            window.center()
            controller = NSWindowController(window: window)
        }
        NSApp.activate()
        controller?.showWindow(nil)
        controller?.window?.makeKeyAndOrderFront(nil)
        Log.write("usage window shown")
    }
}

/// Toolbar-style tabs, one SwiftUI pane each. The window takes each pane's ideal height, so no pane scrolls.
final class SettingsTabController: NSTabViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        tabStyle = .toolbar
        for tab in SettingsTab.allCases {
            let hosting = NSHostingController(rootView: tab.pane.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] height in
                // After the layout pass that reports the new height, while the old one still holds the window open.
                DispatchQueue.main.async { self?.fitWindow(to: height, of: tab) }
            })
            hosting.sizingOptions = [.preferredContentSize]
            let item = NSTabViewItem(viewController: hosting)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.title)
            addTabViewItem(item)
        }
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        updateTitle()
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        updateTitle()
    }

    /// AppKit fits the window to a pane when its tab is picked, but doesn't shrink it when the open pane does: Alerts
    /// goes off, a row folds, a sign-in ends. The window follows then too, its title bar staying where it is.
    private func fitWindow(to height: CGFloat, of tab: SettingsTab) {
        guard let window = view.window, height > 0, SettingsTab.allCases.firstIndex(of: tab) == selectedTabViewItemIndex else { return }
        let growth = height - window.contentLayoutRect.height
        guard abs(growth) >= 0.5 else { return }
        var frame = window.frame
        frame.size.height += growth
        frame.origin.y -= growth
        window.setFrame(frame, display: true)
    }

    /// macOS convention: the window is titled after the pane.
    private func updateTitle() {
        guard tabViewItems.indices.contains(selectedTabViewItemIndex) else { return }
        view.window?.title = tabViewItems[selectedTabViewItemIndex].label
    }
}

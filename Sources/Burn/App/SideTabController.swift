import AppKit
import SwiftUI

/// Sizes and timings from the design, in points and seconds.
enum SideTabMetrics {
    /// Wide enough for the ring, with 4 pt either side.
    static let tabSize = CGSize(width: 26, height: 56)
    static let tabCenterFromTop: CGFloat = 148
    static let fillet: CGFloat = 7
    static let peekHeight: CGFloat = 44
    static let panelGapBelowMenuBar: CGFloat = 11
    static let panelRadius: CGFloat = 26
    /// The panel's curves where it meets the screen's edge. Any larger and they'd run into the menu bar.
    static let panelFillet: CGFloat = panelGapBelowMenuBar
    /// Room around the panel for its shadow and the glow.
    static let glowRoom: CGFloat = 40
    /// How far the glass runs past the screen's edge, so its own edge on that side is out of sight.
    static let glassBleed: CGFloat = 40
    /// A review pin lets go by itself after this long, so it can't leave the panel stuck open.
    static let pinLimit: TimeInterval = 20
    /// How long the pointer has to rest on the tab before it opens, so passing over it does nothing.
    static let restTime: TimeInterval = 0.25
    static let closeDelay: TimeInterval = 0.32
    static let peekDuration: TimeInterval = 2.4
    /// The pointer can be this far above or below the tab and still count as on it.
    static let verticalReach: CGFloat = 6
    /// Leaving the panel by less than this doesn't close it.
    static let panelReach: CGFloat = 14
}

/// The alert: who, and how long they have.
struct SideTabPeek: Equatable {
    var label: String
    var time: String
    var providerID: ProviderID

    /// Measured here instead of through layout, so the tab can spring to its final width.
    var width: CGFloat {
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let measure = { (text: String) in (text as NSString).size(withAttributes: [.font: font]).width }
        // Padding, tile, gap, label, gap, the least space between the two sides, gap, flame, gap, time, padding.
        return (11 + 16 + 6 + measure(label) + 6 + 18 + 6 + 12 + 4 + measure(time) + 12).rounded(.up)
    }
}

@MainActor
@Observable
final class SideTabModel {
    enum Mode: Equatable {
        case rest, peek, open
    }

    var mode = Mode.rest
    var mood = SideTabSignal.Mood.calm
    var peek: SideTabPeek?
    var panelHeight: CGFloat = 400
    let edge: SideTabEdge
    let menuBarHeight: CGFloat

    init(edge: SideTabEdge, menuBarHeight: CGFloat) {
        self.edge = edge
        self.menuBarHeight = menuBarHeight
    }

    var size: CGSize {
        switch mode {
        case .rest: SideTabMetrics.tabSize
        case .peek: CGSize(width: peek?.width ?? SideTabMetrics.tabSize.width, height: SideTabMetrics.peekHeight)
        case .open: CGSize(width: PanelController.width, height: panelHeight)
        }
    }

    var fillet: CGFloat {
        mode == .open ? SideTabMetrics.panelFillet : SideTabMetrics.fillet
    }

    var top: CGFloat {
        mode == .open ? menuBarHeight + SideTabMetrics.panelGapBelowMenuBar : SideTabMetrics.tabCenterFromTop - size.height / 2
    }
}

/// Takes the keyboard only when a text box inside it is clicked. SwiftUI buttons would take it too if the panel simply
/// allowed it, and the next thing you typed in your own app would go missing.
final class SideTabPanel: NSPanel {
    var onMouseDown: (() -> Void)?
    var onCancel: (() -> Void)?
    /// A right-click anywhere but in a text box, which has a menu of its own.
    var onRightClick: (() -> Void)?
    private var textBoxClicked = false

    override var canBecomeKey: Bool { textBoxClicked }
    override var canBecomeMain: Bool { false }

    var isTyping: Bool { isKeyWindow && firstResponder is NSText }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            onMouseDown?()
            if isOnTextBox(event) {
                textBoxClicked = true
                makeKey()
            }
        }
        if event.isMenuClick, !isOnTextBox(event) {
            onRightClick?()
            return
        }
        super.sendEvent(event)
    }

    private func isOnTextBox(_ event: NSEvent) -> Bool {
        guard let content = contentView, let frame = content.superview else { return false }
        let hit = content.hitTest(frame.convert(event.locationInWindow, from: nil))
        return hit is NSText || hit is NSTextField
    }

    override func resignKey() {
        super.resignKey()
        textBoxClicked = false
    }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    /// Gives the keyboard back to the app that had it.
    func releaseKeyboard() {
        guard isKeyWindow else { return }
        orderOut(nil)
        orderFrontRegardless()
    }
}

/// A click counts the first time, even though the panel isn't the focused window.
final class SideTabHost: NSHostingView<SideTabRoot> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private extension NSEvent {
    /// A right-click, or its stand-in, a click with Control held.
    var isMenuClick: Bool { type == .rightMouseDown || type == .leftMouseDown && modifierFlags.contains(.control) }
}

/// Takes the clicks on the resting tab. The tab's own window is far larger than the tab, and has to let clicks through
/// to the apps under it, so this one is exactly the tab's size. It draws nothing.
final class SideTabClicks: NSPanel {
    init(frame: NSRect, onClick: @escaping () -> Void, onRightClick: @escaping () -> Void, onMove: @escaping () -> Void) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        isMovable = false
        hidesOnDeactivate = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // Said outright, macOS sends it the clicks even though it is see-through.
        ignoresMouseEvents = false
        contentView = Target(onClick: onClick, onRightClick: onRightClick, onMove: onMove)
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private final class Target: NSView {
        let onClick: () -> Void, onRightClick: () -> Void, onMove: () -> Void

        init(onClick: @escaping () -> Void, onRightClick: @escaping () -> Void, onMove: @escaping () -> Void) {
            self.onClick = onClick
            self.onRightClick = onRightClick
            self.onMove = onMove
            super.init(frame: .zero)
            // The shared pointer watch can't see moves that land on this window.
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { event.isMenuClick ? onRightClick() : onClick() }
        override func rightMouseDown(with event: NSEvent) { onRightClick() }
        override func mouseEntered(with event: NSEvent) { onMove() }
        override func mouseMoved(with event: NSEvent) { onMove() }
        override func mouseExited(with event: NSEvent) { onMove() }
    }
}

/// One tab on one display: a transparent window pinned to the edge that ignores the mouse until it opens.
@MainActor
final class SideTabController {
    let model: SideTabModel
    let panel: SideTabPanel
    private(set) var clicks: SideTabClicks!
    private let screenFrame: NSRect
    private let edge: SideTabEdge
    private let onOpen: () -> Void

    private var pending: DispatchWorkItem?
    private var peekEnd: DispatchWorkItem?
    private var pointerOnTab = false
    private var menuIsOpen = false
    /// Kept open by `burn://sidetab?state=open`, for reviewing the design.
    private var pinned = false
    private var pinEnd: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private var openedAt = Date.now
    private var clicksSinceOpen = 0

    var isOpen: Bool { model.mode == .open }

    init(screen: NSScreen, edge: SideTabEdge, store: UsageStore, onOpen: @escaping () -> Void) {
        self.edge = edge
        self.onOpen = onOpen
        screenFrame = screen.frame
        let bar = screen.frame.maxY - screen.visibleFrame.maxY
        let model = SideTabModel(edge: edge, menuBarHeight: bar > 10 ? bar : 28)
        self.model = model

        let canvas = CGSize(width: PanelController.width + SideTabMetrics.glowRoom, height: screen.frame.height)
        let origin = NSPoint(x: edge == .left ? screen.frame.minX : screen.frame.maxX - canvas.width, y: screen.frame.minY)
        panel = SideTabPanel(contentRect: NSRect(origin: origin, size: canvas),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let host = SideTabHost(rootView: SideTabRoot(model: model, store: store, canvas: canvas))
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(NSRect(origin: origin, size: canvas), display: false)
        panel.orderFrontRegardless()

        panel.onMouseDown = { [weak self] in self?.clicksSinceOpen += 1 }
        panel.onCancel = { [weak self] in self?.close(because: "escape") }
        panel.onRightClick = { [weak self] in
            // The open window is as tall as the screen; only the panel in it has a menu.
            guard let self, self.panelZone.insetBy(dx: SideTabMetrics.panelReach, dy: SideTabMetrics.panelReach).contains(NSEvent.mouseLocation) else { return }
            self.showMenu()
        }
        clicks = SideTabClicks(frame: tabFrame,
                               onClick: { [weak self] in
                                   self?.cancelPending()
                                   self?.open()
                               },
                               onRightClick: { [weak self] in self?.showMenu() },
                               onMove: { [weak self] in self?.pointerMoved(to: NSEvent.mouseLocation) })
        clicks.orderFrontRegardless()
        watchMenusAndKeyboard()
    }

    func remove() {
        pending?.cancel()
        peekEnd?.cancel()
        pinEnd?.cancel()
        observers.forEach(NotificationCenter.default.removeObserver)
        panel.releaseKeyboard()
        panel.orderOut(nil)
        clicks.orderOut(nil)
    }

    // MARK: Where the pointer counts

    /// The resting tab itself, on the screen.
    private var tabFrame: NSRect {
        let size = SideTabMetrics.tabSize
        return NSRect(x: edge == .left ? screenFrame.minX : screenFrame.maxX - size.width,
                      y: screenFrame.maxY - SideTabMetrics.tabCenterFromTop - size.height / 2, width: size.width, height: size.height)
    }

    private var tabZone: NSRect {
        let size = SideTabMetrics.tabSize
        let y = screenFrame.maxY - SideTabMetrics.tabCenterFromTop - size.height / 2 - SideTabMetrics.verticalReach
        let height = size.height + SideTabMetrics.verticalReach * 2
        // One extra point past the edge, because the pointer can rest exactly on the screen's boundary.
        return edge == .left
            ? NSRect(x: screenFrame.minX - 1, y: y, width: size.width + 1, height: height)
            : NSRect(x: screenFrame.maxX - size.width, y: y, width: size.width + 1, height: height)
    }

    private var panelZone: NSRect {
        let width = PanelController.width, height = model.panelHeight
        let top = screenFrame.maxY - model.menuBarHeight - SideTabMetrics.panelGapBelowMenuBar
        let x = edge == .left ? screenFrame.minX : screenFrame.maxX - width
        return NSRect(x: x, y: top - height, width: width, height: height)
            .insetBy(dx: -SideTabMetrics.panelReach, dy: -SideTabMetrics.panelReach)
    }

    func pointerMoved(to point: NSPoint) {
        if isOpen {
            guard !pinned else { return }
            // Stay open while a menu is showing or the text box has the keyboard.
            if panelZone.contains(point) || menuIsOpen || panel.isTyping {
                cancelPending()
            } else if pending == nil {
                schedule(after: SideTabMetrics.closeDelay) { [weak self] in self?.close(because: "pointer left") }
            }
            return
        }

        guard tabZone.contains(point) else {
            if pointerOnTab, pending != nil { Log.write("side tab: passed over without opening") }
            cancelPending()
            pointerOnTab = false
            return
        }
        pointerOnTab = true

        // Dragging a scroll bar or a file past the tab shouldn't open it.
        // Nor should pointing at it while a menu is up.
        if NSEvent.pressedMouseButtons != 0 || menuIsOpen {
            cancelPending()
        } else if pending == nil {
            schedule(after: SideTabMetrics.restTime) { [weak self] in self?.open() }
        }
    }

    private func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.pending = nil
                action()
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelPending() {
        pending?.cancel()
        pending = nil
    }

    // MARK: States

    func open(pinned: Bool = false) {
        self.pinned = pinned
        pinEnd?.cancel()
        if pinned {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.pinned = false
                    self?.pointerMoved(to: NSEvent.mouseLocation)
                }
            }
            pinEnd = work
            DispatchQueue.main.asyncAfter(deadline: .now() + SideTabMetrics.pinLimit, execute: work)
        }
        guard !isOpen else { return }
        peekEnd?.cancel()
        onOpen()
        openedAt = .now
        clicksSinceOpen = 0
        panel.ignoresMouseEvents = false
        clicks.orderOut(nil)
        model.mode = .open
        Log.write("side tab: opened on the \(edge.rawValue) edge")
    }

    func close(because reason: String) {
        cancelPending()
        pinEnd?.cancel()
        pinned = false
        pointerOnTab = false
        guard isOpen else { return }
        let seconds = Date.now.timeIntervalSince(openedAt)
        Log.write("side tab: closed (\(reason)) after \(String(format: "%.1f", seconds))s, \(clicksSinceOpen) clicks")
        panel.releaseKeyboard()
        panel.ignoresMouseEvents = true
        clicks.orderFrontRegardless()
        model.mode = .rest
    }

    /// The menu bar icon's menu, at the pointer. The tab stays as it is, at rest or open, while the menu is up.
    private func showMenu() {
        cancelPending()
        Log.write("side tab: menu")
        BurnMenu.shared.make().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        // The pointer may have left with the menu.
        pointerMoved(to: NSEvent.mouseLocation)
    }

    /// Slides out to say which account is running out, then tucks back to the glow.
    func showPeek(_ peek: SideTabPeek) {
        guard !isOpen else { return }
        model.peek = peek
        model.mode = .peek
        peekEnd?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.model.mode == .peek else { return }
                self.model.mode = .rest
            }
        }
        peekEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + SideTabMetrics.peekDuration, execute: work)
    }

    private func watchMenusAndKeyboard() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.menuIsOpen = true
                self.cancelPending()
            }
        })
        observers.append(center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuIsOpen = false }
        })
        // Clicking in another app takes the keyboard back; close if the pointer has gone too.
        observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved(to: NSEvent.mouseLocation) }
        })
    }
}

/// Every tab: which displays get one, the pointer watch they share, and what the store has to say to them.
@MainActor
final class SideTabs {
    static let shared = SideTabs()

    private var tabs: [SideTabController] = []
    private var monitors: [Any] = []
    private var builtFor: (frames: [NSRect], edge: SideTabEdge)?
    /// Windows the alert has already spoken about since launch.
    private var warned: Set<String> = []
    private var hideClassicPanel: () -> Void = {}
    private let store = UsageStore.shared

    /// For capturing the design from a script.
    var reviewWindow: NSWindow? { tabs.first?.panel }

    func start() {
        // Everything that closes the panel closes an open tab too, so Settings doesn't open behind it.
        hideClassicPanel = PanelActions.shared.hide
        let hide = hideClassicPanel
        PanelActions.shared.hide = { [weak self] in
            hide()
            self?.tabs.forEach { $0.close(because: "panel action") }
        }
        let center = NotificationCenter.default
        center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sync() }
        }
        // Burn's own windows have to pass mouse moves along, or the tab goes deaf while Settings is in front.
        center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            nonisolated(unsafe) let window = note.object as? NSWindow
            MainActor.assumeIsolated { window?.acceptsMouseMovedEvents = true }
        }
        sync()
        observeSettings()
        observeStore()
    }

    private func observeSettings() {
        withObservationTracking {
            _ = Preferences.shared.sideTabEnabled
            _ = Preferences.shared.sideTabEdge
        } onChange: {
            Task { @MainActor [weak self] in
                self?.sync()
                self?.observeSettings()
            }
        }
    }

    private func observeStore() {
        withObservationTracking {
            _ = store.snapshots
            _ = store.paces
            _ = Preferences.shared.hiddenAccountIDs
        } onChange: {
            Task { @MainActor [weak self] in
                self?.evaluate()
                self?.observeStore()
            }
        }
    }

    /// Builds the tabs to match the setting and the displays. macOS announces screen changes for more than displays
    /// moving, and rebuilding would close an open panel, so nothing happens unless something really changed.
    private func sync() {
        guard Preferences.shared.sideTabEnabled else {
            stop()
            return
        }
        let edge = Preferences.shared.sideTabEdge
        let frames = NSScreen.screens.map(\.frame)
        if let built = builtFor, built.frames == frames, built.edge == edge { return }
        builtFor = (frames, edge)

        tabs.forEach { $0.remove() }
        tabs = Self.screens(for: edge).map { screen in
            SideTabController(screen: screen, edge: edge, store: store) { [weak self] in self?.hideClassicPanel() }
        }
        Log.write("side tab: \(tabs.count) on the \(edge.rawValue) edge")
        watchPointer()
        evaluate()
    }

    private func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        tabs.forEach { $0.remove() }
        tabs = []
        builtFor = nil
    }

    /// The displays where that edge is a real edge. There's always at least one: whichever display is furthest that way.
    private static func screens(for edge: SideTabEdge) -> [NSScreen] {
        let free = NSScreen.screens.filter { screen in
            let others = NSScreen.screens.filter { $0 != screen }.map(\.frame)
            return SideTabSignal.edgeIsFree(edge, of: screen.frame, others: others,
                                            atY: screen.frame.maxY - SideTabMetrics.tabCenterFromTop)
        }
        return free.isEmpty ? NSScreen.screens : free
    }

    private func watchPointer() {
        guard monitors.isEmpty else { return }
        // Watching the pointer needs no permission; nothing is read but its position. Nothing here refreshes usage:
        // the vendors throttle, and resting on the tab shouldn't cost a request.
        let moved: (NSEvent) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                let point = NSEvent.mouseLocation
                self?.tabs.forEach { $0.pointerMoved(to: point) }
            }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: moved) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { moved($0); return $0 }) {
            monitors.append(local)
        }
    }

    /// The glow follows the numbers; the alert speaks once for each window that starts running out.
    private func evaluate() {
        guard !tabs.isEmpty else { return }
        let snapshots = store.visibleSnapshots
        let mood = SideTabSignal.mood(snapshots: snapshots, paces: store.paces)
        tabs.forEach { $0.model.mood = mood }

        guard !Preferences.shared.isQuiet(), !tabs.contains(where: \.isOpen),
              let warning = SideTabSignal.warnings(snapshots: snapshots, paces: store.paces).first(where: { !warned.contains($0.key) }),
              let snapshot = snapshots.first(where: { $0.id == warning.accountID }) else { return }
        warned.insert(warning.key)
        let peek = SideTabPeek(label: "\(Preferences.shared.label(for: snapshot)) \(warning.windowTitle.lowercased())",
                               time: "out in \(Relative.countdown(to: warning.runOut))",
                               providerID: warning.providerID)
        Log.write("side tab: alert for \(peek.label), \(peek.time)")
        tabs.forEach { $0.showPeek(peek) }
    }

    /// `burn://sidetab?state=open|rest|peek`, for reviewing the design.
    func review(state: String) {
        switch state {
        case "open": tabs.forEach { $0.open(pinned: true) }
        case "rest": tabs.forEach { $0.close(because: "review") }
        case "peek":
            let sample = SideTabPeek(label: "Personal session", time: "out in 25m", providerID: .claude)
            tabs.forEach { $0.showPeek(sample) }
        default: break
        }
    }
}

// MARK: - The view

/// The tab, drawn as part of the screen's edge: curved where it meets the edge, like the notch. The outline carries on
/// past that edge, so a line drawn along it never runs down the side of the screen.
struct SideTabShape: Shape {
    var radius: CGFloat
    var fillet: CGFloat
    var onLeft: Bool
    /// Moves the outline inward, for a line just inside it. The corners tighten and the curves at the screen's edge
    /// widen, so it stays parallel all the way round.
    var inset: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(radius, fillet) }
        set {
            radius = newValue.first
            fillet = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let f = fillet
        let top = rect.minY + f + inset, bottom = rect.maxY - f - inset
        let side = rect.minX + inset, edge = rect.maxX + inset
        let curveEnds = rect.maxX - f
        let pastEdge = rect.maxX + 20
        let r = max(0, min(radius, (rect.height - f * 2) / 2, rect.width - f) - inset)
        // Drawn for the right edge; the left edge is its mirror image.
        var p = Path()
        p.move(to: CGPoint(x: pastEdge, y: rect.minY))
        p.addLine(to: CGPoint(x: edge, y: rect.minY))
        p.addArc(tangent1End: CGPoint(x: edge, y: top), tangent2End: CGPoint(x: curveEnds, y: top), radius: f + inset)
        p.addArc(tangent1End: CGPoint(x: side, y: top), tangent2End: CGPoint(x: side, y: bottom), radius: r)
        p.addArc(tangent1End: CGPoint(x: side, y: bottom), tangent2End: CGPoint(x: curveEnds, y: bottom), radius: r)
        p.addArc(tangent1End: CGPoint(x: edge, y: bottom), tangent2End: CGPoint(x: edge, y: rect.maxY), radius: f + inset)
        p.addLine(to: CGPoint(x: pastEdge, y: rect.maxY))
        p.closeSubpath()
        guard onLeft else { return p }
        return p.applying(CGAffineTransform(translationX: rect.minX + rect.maxX, y: 0).scaledBy(x: -1, y: 1))
    }
}

/// The tab's ground, in every state: the glass the panel and Settings use, cut to the tab's curves, so nothing changes
/// colour as one state grows into the next. Older versions of macOS get the same colour, solid.
struct SideTabGround: View {
    var radius: CGFloat
    var fillet: CGFloat
    var onLeft: Bool

    var body: some View {
        GroundSurface(
            outline: SideTabShape(radius: radius, fillet: fillet, onLeft: onLeft),
            line: SideTabShape(radius: radius, fillet: fillet, onLeft: onLeft, inset: 0.5),
            radius: radius,
            top: fillet,
            bleed: EdgeInsets(top: 0, leading: onLeft ? SideTabMetrics.glassBleed : 0, bottom: 0, trailing: onLeft ? 0 : SideTabMetrics.glassBleed),
            allowsMaterial: false)
    }
}

struct SideTabRoot: View {
    var model: SideTabModel
    var store: UsageStore
    var canvas: CGSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var onLeft: Bool { model.edge == .left }

    private var shellAnimation: Animation {
        if reduceMotion { return .easeOut(duration: 0.18) }
        return model.mode == .rest ? .spring(response: 0.34, dampingFraction: 0.9) : .spring(response: 0.5, dampingFraction: 0.74)
    }

    /// Which way is into the screen: the glow and the shadow lean that way.
    private var inward: CGFloat { onLeft ? 1 : -1 }

    private var radius: CGFloat {
        switch model.mode {
        case .rest: 10
        case .peek: 16
        case .open: SideTabMetrics.panelRadius
        }
    }

    /// The amber or red light at rest, and the open panel's shadow.
    private var glow: (near: Color, far: Color, farRadius: CGFloat, offset: CGSize) {
        guard model.mode != .open else { return (.clear, .black.opacity(0.42), 18, CGSize(width: 0, height: 7)) }
        let offset = CGSize(width: inward * 6, height: 0)
        switch model.mood {
        case .calm: return (.clear, .clear, 0, offset)
        case .close: return (Color(red: 242 / 255, green: 201 / 255, blue: 114 / 255).opacity(0.6),
                             Color(red: 242 / 255, green: 201 / 255, blue: 114 / 255).opacity(0.3), 12, offset)
        case .runningOut: return (Color(red: 1, green: 70 / 255, blue: 50 / 255).opacity(0.75),
                                  Color(red: 243 / 255, green: 33 / 255, blue: 50 / 255).opacity(0.45), 13, offset)
        }
    }

    /// A hairline, so the resting tab can still be found on a dark desktop.
    private var rim: Color {
        model.mode == .rest && model.mood == .calm ? .white.opacity(0.16) : .clear
    }

    var body: some View {
        let size = model.size
        let fillet = model.fillet
        let shape = SideTabShape(radius: radius, fillet: fillet, onLeft: onLeft)

        ZStack(alignment: onLeft ? .topLeading : .topTrailing) {
            Color.clear
            ZStack {
                // Cut away inside the shape, so the glow and the shadow can't show through the glass.
                shape.fill(.black)
                    .shadow(color: glow.near, radius: 5, x: inward * 2)
                    .shadow(color: glow.far, radius: glow.farRadius, x: glow.offset.width, y: glow.offset.height)
                    .mask {
                        ZStack {
                            Rectangle().padding(-SideTabMetrics.glowRoom)
                            shape.blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
                SideTabGround(radius: radius, fillet: fillet, onLeft: onLeft)
                    .overlay { shape.stroke(rim, lineWidth: 1) }
            }
                .allowsHitTesting(false)
                .frame(width: size.width, height: size.height + fillet * 2)
                .overlay { restContent.frame(width: size.width, height: size.height) }
                .overlay { peekContent.frame(width: size.width, height: size.height) }
                .overlay { panelContent.frame(width: size.width, height: size.height) }
                .padding(.top, model.top - fillet)
        }
        .frame(width: canvas.width, height: canvas.height)
        .environment(\.colorScheme, .dark)
        .animation(shellAnimation, value: model.mode)
    }

    /// The real panel, at its own size, on the glass. It keeps its size and slides out with the tab, like a drawer, while
    /// each part inside arrives on its own time (see `PanelEntrance`).
    private var panelContent: some View {
        let open = model.mode == .open
        return PanelView(store: store)
            .environment(\.panelEntrance, PanelEntrance(isStaged: true, isIn: open, reduceMotion: reduceMotion, fromEdge: onLeft ? -1 : 1))
            .frame(width: PanelController.width)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.panelHeight = $0 }
            // Moves as one block with the tab. Without this, each piece inherits the tab's movement and replays it on
            // its own delayed timer, so text flies in from the wrong place.
            .geometryGroup()
            .frame(width: model.size.width, height: model.size.height, alignment: onLeft ? .topTrailing : .topLeading)
            .clipped()
            // The container itself only has to get out of the way; the pieces do the fading in. Scoped to the opacity,
            // so the clip above keeps moving with the tab instead of jumping ahead of it.
            .animation(.easeOut(duration: open ? 0.05 : 0.1)) { $0.opacity(open ? 1 : 0) }
            .allowsHitTesting(open)
    }

    /// The menu bar's ring. It keeps its place at the screen's edge and fades as the tab grows past it.
    private var restContent: some View {
        let atRest = model.mode == .rest
        return SideTabReading(snapshot: store.headline)
            .frame(width: SideTabMetrics.tabSize.width, height: SideTabMetrics.tabSize.height)
            .geometryGroup()
            .frame(width: model.size.width, height: model.size.height, alignment: onLeft ? .leading : .trailing)
            .animation(.easeOut(duration: atRest ? 0.2 : 0.1).delay(atRest ? 0.12 : 0)) { $0.opacity(atRest ? 1 : 0) }
            .allowsHitTesting(false)
            .accessibilityHidden(!atRest)
    }

    @ViewBuilder
    private var peekContent: some View {
        if let peek = model.peek {
            HStack(spacing: 6) {
                ProviderTile(provider: peek.providerID, size: 16)
                Text(peek.label)
                Spacer(minLength: 18)
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.dark.textCritical)
                    Text(peek.time)
                }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Palette.dark.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.leading, 11)
            .padding(.trailing, 12)
            .frame(width: peek.width, height: SideTabMetrics.peekHeight)
            .frame(width: model.size.width, height: model.size.height, alignment: onLeft ? .trailing : .leading)
            .clipped()
            .opacity(model.mode == .peek ? 1 : 0)
            .allowsHitTesting(false)
        }
    }
}

/// What the tab says at rest: the menu bar's ring, for the same account and in the same colour.
struct SideTabReading: View {
    var snapshot: AccountSnapshot?

    var body: some View {
        let percent = snapshot?.tightest?.usedPercent
        let tone = Theme.tone(forUsedPercent: percent ?? 0, stale: snapshot?.isStale ?? true)
        ZStack {
            Circle().stroke(.white.opacity(0.24), lineWidth: 2.4)
            if let percent, percent > 0 {
                Circle()
                    .trim(from: 0, to: min(1, percent / 100))
                    .stroke(Color(nsColor: tone.nsColor), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            if let snapshot {
                Image(systemName: Theme.tileSymbol(snapshot.providerID))
                    .font(.system(size: 6, weight: .black))
                    .foregroundStyle(.white.opacity(0.9))
            }
        }
        .padding(2.2)
        .frame(width: 18, height: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(percent.map { "Burn, \(Int($0.rounded()))% used" } ?? "Burn")
    }
}

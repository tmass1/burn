import SwiftUI

/// How the side tab's panel arrives, every time it opens. Each account starts a beat after the one above it, and each
/// line inside an account a beat after that, so nothing lands all at once:
///
///     0.00  the tab springs open
///     0.06  the logo, then the header buttons (and an update or incident notice, if any)
///     0.12  the first account: its divider draws out from the screen's edge, its tile pops, its name slides in
///     +0.07 each line: label, then the bar growing with its number counting up in step
///     +0.18 …the forecast stripes shoot past the end of the solid bar
///     +0.50 …a red cap lands where a window won't last
///     +0.30 the account's verdict, last, and the flame on "out in…" flares
///
/// Closing doesn't play it backwards: everything fades together, quickly, and resets out of sight. The regular panel
/// leaves `isStaged` off, and every modifier here then does nothing.
struct PanelEntrance: Equatable, Sendable {
    var isStaged = false
    /// False while the panel is closed: everything waits at its starting point.
    var isIn = true
    var reduceMotion = false
    /// Which side things arrive from: -1 the left edge, 1 the right.
    var fromEdge: CGFloat = 0
    /// When this part of the panel starts, in seconds after the tab begins to open.
    var start: TimeInterval = 0

    func after(_ seconds: TimeInterval) -> PanelEntrance {
        var later = self
        later.start += seconds
        return later
    }

    /// When each part starts.
    enum Timing {
        static let logo: TimeInterval = 0.06
        static let legend: TimeInterval = 0.16
        static let buttons: TimeInterval = 0.2
        static let firstAccount: TimeInterval = 0.12
        static let accountStep: TimeInterval = 0.06
        /// The last account starts within this long of the first, however many there are, so a long list doesn't drag.
        static let accountsSpan: TimeInterval = 0.3
        static let lineStart: TimeInterval = 0.07
        static let lineStep: TimeInterval = 0.045

        static func account(_ index: Int, of count: Int) -> TimeInterval {
            firstAccount + Double(index) * min(accountStep, accountsSpan / Double(max(1, count - 1)))
        }

        static func line(_ index: Int) -> TimeInterval {
            lineStart + Double(index) * lineStep
        }
    }

    enum Curve {
        /// Slides into place and stops without bouncing: text.
        case settle
        /// A little overshoot: tiles, chips, caps.
        case pop
        /// Fast, then a long easing out: the solid bar.
        case grow
        /// The same, a touch shorter: the stripes.
        case sweep
        /// A divider drawing across.
        case draw

        fileprivate var animation: Animation {
            switch self {
            case .settle: .spring(response: 0.42, dampingFraction: 0.86)
            case .pop: .spring(response: 0.34, dampingFraction: 0.58)
            case .grow: .timingCurve(0.22, 1, 0.36, 1, duration: 0.56)
            case .sweep: .timingCurve(0.22, 1, 0.36, 1, duration: 0.5)
            case .draw: .easeOut(duration: 0.42)
            }
        }
    }

    /// For anything that moves or grows. On the way out it jumps back once it has faded, out of sight. That jump has
    /// to last a moment, however short: an animation of no length at all ignores its delay and happens straight away.
    func moving(_ curve: Curve, after delay: TimeInterval = 0) -> Animation {
        guard isIn else { return .linear(duration: 0.01).delay(0.16) }
        guard !reduceMotion else { return .linear(duration: 0) }
        return curve.animation.delay(start + delay)
    }

    func fading(after delay: TimeInterval = 0) -> Animation {
        guard isIn else { return .easeOut(duration: 0.1) }
        guard !reduceMotion else { return .easeOut(duration: 0.2) }
        return .easeOut(duration: 0.24).delay(start + delay)
    }
}

extension EnvironmentValues {
    @Entry var panelEntrance = PanelEntrance()
}

private struct EntranceModifier: ViewModifier {
    var after: TimeInterval
    var slide: CGFloat
    var scale: CGFloat
    var anchor: UnitPoint
    var curve: PanelEntrance.Curve

    @Environment(\.panelEntrance) private var entrance

    func body(content: Content) -> some View {
        if entrance.isStaged {
            content
                .offset(x: entrance.isIn ? 0 : entrance.fromEdge * slide)
                .scaleEffect(entrance.isIn ? 1 : scale, anchor: anchor)
                .animation(entrance.moving(curve, after: after), value: entrance.isIn)
                .opacity(entrance.isIn ? 1 : 0)
                .animation(entrance.fading(after: after), value: entrance.isIn)
        } else {
            content
        }
    }
}

/// A divider that draws out from the edge of the screen the panel came from.
private struct DrawnFromEdge: ViewModifier {
    @Environment(\.panelEntrance) private var entrance

    func body(content: Content) -> some View {
        if entrance.isStaged {
            content
                .scaleEffect(x: entrance.isIn ? 1 : 0, anchor: entrance.fromEdge < 0 ? .leading : .trailing)
                .animation(entrance.moving(.draw), value: entrance.isIn)
        } else {
            content
        }
    }
}

/// The flame on "out in…": it catches, overshoots and settles, with a short glow.
private struct Flare: ViewModifier {
    var color: Color

    private struct Frame {
        var scale: CGFloat = 1
        var glow: Double = 0
    }

    @Environment(\.panelEntrance) private var entrance

    func body(content: Content) -> some View {
        if entrance.isStaged, !entrance.reduceMotion {
            let wait = entrance.start
            content.keyframeAnimator(initialValue: Frame(), trigger: entrance.isIn) { view, frame in
                view
                    .scaleEffect(frame.scale, anchor: .bottom)
                    .shadow(color: color.opacity(frame.glow), radius: 5)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    LinearKeyframe(0.4, duration: wait)
                    CubicKeyframe(1.28, duration: 0.17)
                    CubicKeyframe(0.94, duration: 0.13)
                    CubicKeyframe(1, duration: 0.15)
                }
                KeyframeTrack(\.glow) {
                    LinearKeyframe(0, duration: wait)
                    CubicKeyframe(0.95, duration: 0.16)
                    CubicKeyframe(0, duration: 0.55)
                }
            }
        } else {
            content
        }
    }
}

extension View {
    /// Arrives this long after its part of the panel starts: fading in, and optionally sliding from the screen's edge
    /// or scaling up.
    func entrance(after: TimeInterval = 0, slide: CGFloat = 0, scale: CGFloat = 1, anchor: UnitPoint = .center,
                  curve: PanelEntrance.Curve = .settle) -> some View {
        modifier(EntranceModifier(after: after, slide: slide, scale: scale, anchor: anchor, curve: curve))
    }

    func drawnFromEdge() -> some View {
        modifier(DrawnFromEdge())
    }

    func flare(_ color: Color) -> some View {
        modifier(Flare(color: color))
    }
}

/// A whole number that counts as it animates, so it can keep pace with the bar beside it.
struct CountUp: View, Animatable {
    var value: Double

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text("\(Int(value.rounded()))")
    }
}

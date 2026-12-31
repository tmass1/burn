import AppKit
import SwiftUI

/// The ground the panel, Settings, Usage and the side tab share: Fritter's glass. Clear Liquid Glass, tinted with the frame's near
/// black, a second thinner veil of the same colour over it, and a lit rim. The values are Fritter's own (its glass.rs
/// and index.css), so the two apps look like a set.
enum GroundTint {
    /// The frame colour mixed into the glass itself.
    static let glass = 0.69
    /// The veil of the same colour laid over the glass. Light is the one departure: Fritter uses 0.22, with no small
    /// text on the glass, and here that text would drop to 1.5:1 over a dark window. Measured over white, black, text
    /// and colour with the window active, when the glass is clearest; measure again before lowering either.
    static let dark = 0.65
    static let light = 0.75
    static let increasedContrast = 0.94
    /// Over the older blur material, which already greys what's behind it.
    static let darkOnMaterial = 0.62
    static let lightOnMaterial = 0.75

    static func veil(dark isDark: Bool, reduceTransparency: Bool, increaseContrast: Bool, liquid: Bool = true) -> Double {
        if reduceTransparency { return 1 }
        if increaseContrast { return increasedContrast }
        if liquid { return isDark ? dark : light }
        return isDark ? darkOnMaterial : lightOnMaterial
    }
}

/// Fills a window behind its content.
struct GroundGlass: View {
    var radius: CGFloat = Theme.panelRadius

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        GroundSurface(outline: shape, line: shape.inset(by: 0.5), radius: radius, glassRadius: radius)
    }
}

/// The ground in any outline: the windows' rounded rectangle, or the side tab's curves. macOS 26 and later get Liquid
/// Glass, older versions the blur material, and Reduce Transparency the frame's colour, solid.
struct GroundSurface<Outline: Shape, Line: Shape>: View {
    var outline: Outline
    /// The outline half a point in, where the rim is drawn.
    var line: Line
    /// The outline's corners. The light along the top reaches this far down.
    var radius: CGFloat
    /// The glass's own corners. Square will do where the outline cuts them off.
    var glassRadius: CGFloat = 0
    /// How far down the outline's top edge is.
    var top: CGFloat = 0
    /// How far the glass runs past the outline, to keep its own edge out of sight.
    var bleed = EdgeInsets()
    /// The older blur can only be cut to a rounded rectangle; any other outline is solid there.
    var allowsMaterial = true

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let frame = Palette.resolve(scheme).frame
        ZStack {
            if !isSolid {
                if #available(macOS 26, *) {
                    // Negative padding, so the overhang doesn't count towards this view's size.
                    ClearGlass(radius: glassRadius, tint: NSColor(frame).withAlphaComponent(GroundTint.glass))
                        .padding(EdgeInsets(top: -bleed.top, leading: -bleed.leading, bottom: -bleed.bottom, trailing: -bleed.trailing))
                } else {
                    WindowMaterial(radius: glassRadius)
                }
            }
            outline.fill(frame.opacity(veil))
            if !isSolid { GroundRim(line: line, radius: radius, top: top) }
        }
        .clipShape(outline)
    }

    private var liquid: Bool { if #available(macOS 26, *) { true } else { false } }
    private var isSolid: Bool { reduceTransparency || (!liquid && !allowsMaterial) }

    private var veil: Double {
        GroundTint.veil(dark: scheme == .dark, reduceTransparency: isSolid, increaseContrast: contrast == .increased, liquid: liquid)
    }
}

/// The public clear glass, the size of the window: it blurs what's behind lightly and bends it at the rim. macOS
/// frosts it over while the window isn't the active one, which the side tab never is; no public setting changes that.
@available(macOS 26, *)
private struct ClearGlass: NSViewRepresentable {
    var radius: CGFloat
    var tint: NSColor

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .clear
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {
        view.cornerRadius = radius
        view.tintColor = tint
    }
}

/// The light on the glass: a hairline all round, brighter along the top, and a faint sheen under it.
private struct GroundRim<Line: Shape>: View {
    var line: Line
    var radius: CGFloat
    var top: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [.white.opacity(0.041), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 24)
                .padding(.top, top)
            line.stroke(.white.opacity(0.037), lineWidth: 1)
            line.stroke(.white.opacity(0.115), lineWidth: 1)
                .mask(alignment: .top) { LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom).frame(height: top + radius) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }
}

/// The ground behind a titled window. It sits below the content and the title bar and takes no clicks, so the title
/// bar matches the page and still drags the window.
final class WindowGround: NSHostingView<GroundGlass> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    static func install(in window: NSWindow, radius: CGFloat) {
        guard let content = window.contentView, let frame = content.superview,
              !frame.subviews.contains(where: { $0 is WindowGround }) else { return }
        window.isOpaque = false
        window.backgroundColor = .clear
        let ground = WindowGround(rootView: GroundGlass(radius: radius))
        ground.sizingOptions = []
        ground.safeAreaRegions = []
        ground.frame = frame.bounds
        ground.autoresizingMask = [.width, .height]
        frame.addSubview(ground, positioned: .below, relativeTo: content)
    }
}

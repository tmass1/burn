import AppKit
import SwiftUI
import XCTest
@testable import Burn

final class GroundTintTests: XCTestCase {
    func testTheGroundIsSeeThroughByDefault() {
        for dark in [true, false] {
            for liquid in [true, false] {
                XCTAssertLessThan(GroundTint.veil(dark: dark, reduceTransparency: false, increaseContrast: false, liquid: liquid), 1)
            }
        }
    }

    func testReduceTransparencyIsSolid() {
        XCTAssertEqual(GroundTint.veil(dark: true, reduceTransparency: true, increaseContrast: false), 1)
        XCTAssertEqual(GroundTint.veil(dark: false, reduceTransparency: true, increaseContrast: true), 1)
    }

    func testIncreaseContrastIsDenserThanUsual() {
        for dark in [true, false] {
            for liquid in [true, false] {
                XCTAssertGreaterThan(GroundTint.veil(dark: dark, reduceTransparency: false, increaseContrast: true, liquid: liquid),
                                     GroundTint.veil(dark: dark, reduceTransparency: false, increaseContrast: false, liquid: liquid))
            }
        }
    }

    /// Reduce Transparency shows the frame's colour, and sheets the page's; text has to read on both, in both appearances.
    func testTextReadsOnTheSolidGrounds() {
        for p in [Palette.dark, Palette.light] {
            for ground in [p.frame, p.page] {
                XCTAssertGreaterThanOrEqual(contrast(p.ink, ground), 7)
                for color in [p.muted, p.textFine, p.textWarning, p.textCritical] {
                    XCTAssertGreaterThanOrEqual(contrast(color, ground), 4.5)
                }
            }
        }
    }

    private func contrast(_ a: Color, _ b: Color) -> Double {
        func luminance(_ color: Color) -> Double {
            let c = NSColor(color).usingColorSpace(.sRGB)!
            func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

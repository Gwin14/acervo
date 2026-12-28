import AcervoKit
import SwiftUI

#if canImport(UIKit)
import UIKit
public typealias PlatformColor = UIColor
#else
import AppKit
public typealias PlatformColor = NSColor
#endif

extension Color {
    public init(_ hex: HexColor) { self.init(.sRGB, red: hex.r, green: hex.g, blue: hex.b) }

    /// One colour per appearance, resolved by the system.
    public nonisolated init(light: String, dark: String) { self.init(light: light, 1, dark: dark, 1) }

    nonisolated init(light: String, _ lightAlpha: Double, dark: String, _ darkAlpha: Double) {
        let l = HexColor(light) ?? .white, d = HexColor(dark) ?? .black
        // SwiftUI may resolve colours on its rendering thread, so these closures belong to no actor.
        #if canImport(UIKit)
        self.init(uiColor: UIColor { @Sendable t in
            let isDark = t.userInterfaceStyle == .dark, c = isDark ? d : l
            return UIColor(red: c.r, green: c.g, blue: c.b, alpha: isDark ? darkAlpha : lightAlpha)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { @Sendable a in
            let isDark = a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, c = isDark ? d : l
            return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: isDark ? darkAlpha : lightAlpha)
        })
        #endif
    }
}

/// The palette: cool greys, one green. Colour otherwise comes from what people save.
public enum Ink {
    /// Library cloth green. The only accent in the app.
    public static let accent = Color(light: "#1D6A4B", dark: "#5DBE91")
    /// Same green for fills that carry white text, in both appearances.
    public static let accentFill = Color(light: "#1D6A4B", dark: "#2A7F5C")
    /// The surface objects rest on.
    public static let desk = Color(light: "#F1F2F2", dark: "#121414")
    /// Grouped content on top of the desk.
    public static let panel = Color(light: "#FFFFFF", dark: "#1C1F1F")
    /// Supporting text. Darker than the system's secondary, so it reads on tinted desks too.
    public static let quiet = Color.primary.opacity(0.64)
    public static let hairline = Color(light: "#D9DCDC", dark: "#2E3232")
    /// Fields and chips that also sit on tinted grounds.
    public static let veil = Color(light: "#FFFFFF", 0.78, dark: "#FFFFFF", 0.09)
    /// Paper of clippings, cards and tickets.
    public static let paper = Color(light: "#FCFCFA", dark: "#26292A")
    public static let paperEdge = Color(light: "#E3E4E2", dark: "#34383A")
    public static let print = Color(light: "#1C1E1E", dark: "#ECEEED")
    public static let printSoft = Color(light: "#5A5F5F", dark: "#A3A9A8")
    nonisolated static let pages = Color(.sRGB, red: 0xE9 / 255, green: 0xE2 / 255, blue: 0xD2 / 255)
    nonisolated static let pagesUnder = Color(.sRGB, red: 0xD8 / 255, green: 0xCF / 255, blue: 0xBC / 255)
    public nonisolated static let rule = Color(light: "#C9D6DA", dark: "#3A4346")
    public nonisolated static let marginRule = Color(light: "#D98A84", dark: "#7C4743")
}

/// The radius scale. Controls are capsules, panels 20, wells 12, objects keep their own physical corners.
public enum Radius {
    public static let panel: CGFloat = 20
    public static let well: CGFloat = 12
}

public enum Motion {
    /// For anything a finger moved.
    public static let settle = Animation.spring(duration: 0.4, bounce: 0)
    public static let lively = Animation.spring(duration: 0.34, bounce: 0.22)
    /// An object crossing the window to its page.
    public static let flight = Animation.spring(duration: 0.46, bounce: 0.1)
    public static let quick = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.2)
    public static let press = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.12)
}

extension View {
    /// The single elevation in the app: an object resting on the desk.
    public func resting(_ u: CGFloat = 1, lifted: Bool = false) -> some View {
        // Flattened first, otherwise every label inside the object casts its own shadow.
        compositingGroup().shadow(color: .black.opacity(lifted ? 0.24 : 0.16), radius: (lifted ? 12 : 4) * u, y: (lifted ? 9 : 2.5) * u)
    }

    public func continuousCorners(_ radius: CGFloat) -> some View {
        clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Press feedback for cards and custom buttons.
public struct PressStyle: ButtonStyle {
    var scale: CGFloat
    public init(scale: CGFloat = 0.97) { self.scale = scale }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.7 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// Deterministic pseudo random numbers, so an item always looks the same.
public nonisolated struct Seeded: RandomNumberGenerator {
    var state: UInt64
    public init(_ seed: Int) { state = UInt64(bitPattern: Int64(seed)) &* 0x9E37_79B9_7F4A_7C15 | 1 }
    public init(_ id: UUID) {
        let b = id.uuid
        self.init(Int(b.0) << 24 | Int(b.1) << 16 | Int(b.2) << 8 | Int(b.3))
    }
    public mutating func next() -> UInt64 {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return state
    }
}

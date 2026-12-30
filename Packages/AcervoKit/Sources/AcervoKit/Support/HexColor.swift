import Foundation

/// A color that travels: stored, synced and drawn without any UI framework.
public struct HexColor: Codable, Sendable, Hashable {
    public var r: Double, g: Double, b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r; self.g = g; self.b = b
    }

    public init?(_ string: String) {
        var s = string.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count >= 6, let v = UInt32(s.prefix(6), radix: 16) else { return nil }
        self.init(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    public var hex: String {
        func c(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", c(r), c(g), c(b))
    }

    public init(from decoder: any Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        self = HexColor(s) ?? HexColor(r: 0.5, g: 0.5, b: 0.5)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(hex)
    }

    public var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    public var isLight: Bool { luminance > 0.36 }

    /// Hue 0...360, saturation 0...1, brightness 0...1.
    public var hsb: (h: Double, s: Double, b: Double) {
        let maxV = max(r, g, b), minV = min(r, g, b), d = maxV - minV
        var h = 0.0
        if d > 0 {
            if maxV == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if maxV == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h *= 60
            if h < 0 { h += 360 }
        }
        return (h, maxV == 0 ? 0 : d / maxV, maxV)
    }

    public init(h: Double, s: Double, b v: Double) {
        let c = v * s, x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1)), m = v - c
        let (r, g, b): (Double, Double, Double) = switch h {
        case ..<60: (c, x, 0)
        case ..<120: (x, c, 0)
        case ..<180: (0, c, x)
        case ..<240: (0, x, c)
        case ..<300: (x, 0, c)
        default: (c, 0, x)
        }
        self.init(r: r + m, g: g + m, b: b + m)
    }

    public func mixed(with other: HexColor, _ t: Double) -> HexColor {
        HexColor(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    public static let black = HexColor(r: 0, g: 0, b: 0)
    public static let white = HexColor(r: 1, g: 1, b: 1)

    /// Keeps the hue but forces a brightness and saturation range, so tinted
    /// objects never turn neon or muddy.
    public func tamed(brightness: ClosedRange<Double>, saturation: ClosedRange<Double> = 0...1) -> HexColor {
        let c = hsb
        return HexColor(h: c.h, s: min(max(c.s, saturation.lowerBound), saturation.upperBound),
                        b: min(max(c.b, brightness.lowerBound), brightness.upperBound))
    }

    /// The everyday color names in every language of the app, so "capa verde" and "green" both find green covers.
    public var familyName: String {
        let c = hsb
        if c.b < 0.16 { return "preto black negro noir schwarz nero" }
        if c.s < 0.12 { return c.b > 0.86 ? "branco white blanco blanc weiss weiß bianco" : "cinza gray grey gris grau grigio" }
        switch c.h {
        case ..<14, 346...: return "vermelho red rojo rouge rot rosso"
        case ..<42: return c.b < 0.55 ? "marrom brown marrón marron braun marrone" : "laranja orange naranja arancione"
        case ..<68: return "amarelo yellow amarillo jaune gelb giallo"
        case ..<165: return "verde green vert grün"
        case ..<195: return "ciano cyan cian türkis"
        case ..<255: return "azul blue bleu blau blu"
        case ..<292: return "roxo purple morado violet lila viola"
        default: return "rosa pink rose"
        }
    }
}

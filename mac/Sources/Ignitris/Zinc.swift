import SwiftUI
import AppKit

// Zinc palette (adopted Dec 8). Every colour is declared once as its dark-mode value (`Color(hex:)`); the light
// variant is derived by one rule so the modes can't drift:
//  • Greys keep their role, not their lightness: page → pale zinc, cards/controls → white, hairlines → pale,
//    text → dark. Muted text stays a readable mid grey.
//  • Dark tinted fills become pale tints of the same hue.
//  • Pastel accents tuned for black become deeper versions that read on white.
//  • Strong mid colours (Ignitris blue) are unchanged.
// The printed report and share card use `Color(fixed:)` on fixed paper and never adapt.

/// Window appearance: follow system, always dark, or always light.
enum Appearance: Int, CaseIterable, Identifiable {
    case system = 0, dark, light
    var id: Int { rawValue }
    var label: String { ["Match Mac", "Dark", "Light"][rawValue] }
    var scheme: ColorScheme? { [nil, .dark, .light][rawValue] }
    var nsAppearance: NSAppearance? { [nil, NSAppearance(named: .darkAqua), NSAppearance(named: .aqua)][rawValue] }
}

enum Zinc {
    typealias RGB = (r: Double, g: Double, b: Double)

    static func isDark(_ a: NSAppearance) -> Bool {
        a.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]).map { $0 == .darkAqua || $0 == .vibrantDark } ?? true
    }

    static func rgb(_ hex: UInt32) -> RGB {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    /// Dynamic colour with explicit dark and light values.
    static func pair(dark: RGB, light: RGB, opacity: Double = 1, lightOpacity: Double? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            isDark(appearance)
                ? NSColor(srgbRed: dark.r, green: dark.g, blue: dark.b, alpha: opacity)
                : NSColor(srgbRed: light.r, green: light.g, blue: light.b, alpha: lightOpacity ?? opacity)
        })
    }

    // Dark-mode grey lightness → light-mode lightness, preserving role: page → pale zinc, surfaces just above → white,
    // hairlines/hover → light grey, text → near black.
    private static let greys: [(Double, Double)] = [
        (0.000, 1.000), (0.045, 1.000), (0.058, 1.000), (0.130, 1.000), (0.160, 0.957), (0.215, 0.906),
        (0.300, 0.866), (0.420, 0.790), (0.520, 0.660), (0.600, 0.560), (0.660, 0.455), (0.760, 0.330),
        (0.870, 0.170), (0.940, 0.075), (1.000, 0.040),
    ]

    private static func lookup(_ l: Double) -> Double {
        for k in 1..<greys.count where l <= greys[k].0 {
            let (a, b) = (greys[k - 1], greys[k])
            return a.1 + (b.1 - a.1) * (l - a.0) / max(b.0 - a.0, 0.0001)
        }
        return greys.last!.1
    }

    /// Light-mode counterpart of a dark-mode colour.
    static func light(_ c: RGB) -> RGB {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), l = (mx + mn) / 2, chroma = mx - mn
        if chroma < 0.075 {
            // Grey: zinc with the dark palette's slight cool cast.
            let v = lookup(l)
            return (v, v, min(1, v + 0.012))
        }
        let hs = hsl(c)
        let h = hs.0
        var s = hs.1
        let nl: Double
        if l < 0.30 {
            nl = 0.955 - l * 0.22          // a dark tinted fill → a pale tint
            s = min(s, 0.85)
        } else if l > 0.60 {
            nl = 0.36 + (1 - l) * 0.22     // a pastel glow → a deeper colour for white paper
            s = min(1, s * 1.12 + 0.06)
        } else {
            return c                        // a strong mid colour stays itself
        }
        return fromHSL(h, s, nl)
    }

    private static func hsl(_ c: RGB) -> (Double, Double, Double) {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), l = (mx + mn) / 2
        guard mx != mn else { return (0, 0, l) }
        let d = mx - mn
        let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        var h: Double
        if mx == c.r { h = (c.g - c.b) / d + (c.g < c.b ? 6 : 0) }
        else if mx == c.g { h = (c.b - c.r) / d + 2 }
        else { h = (c.r - c.g) / d + 4 }
        h /= 6
        return (h, s, l)
    }

    private static func fromHSL(_ h: Double, _ s: Double, _ l: Double) -> RGB {
        guard s > 0 else { return (l, l, l) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
        func f(_ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        return (f(h + 1 / 3), f(h), f(h - 1 / 3))
    }
}

extension Color {
    /// Dark-mode value; light mode derives its partner (see Zinc).
    init(hex: UInt32, opacity: Double = 1) {
        let d = Zinc.rgb(hex)
        self = Zinc.pair(dark: d, light: Zinc.light(d), opacity: opacity)
    }

    /// Hand-picked per mode, for the few colours that define the look: page, cards, borders, text.
    init(dark: UInt32, light: UInt32, opacity: Double = 1) {
        self = Zinc.pair(dark: Zinc.rgb(dark), light: Zinc.rgb(light), opacity: opacity)
    }

    /// Appearance-independent: paper, logo, share images.
    init(fixed hex: UInt32, opacity: Double = 1) {
        let c = Zinc.rgb(hex)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: opacity)
    }

    /// Foreground ink: white on dark, near-black zinc on light. Hairlines and washes use it at low opacity so they read
    /// the same in both modes.
    static let fg = Zinc.pair(dark: (1, 1, 1), light: Zinc.rgb(0x1A1F2C))

    /// Shadow colour; lighter opacity on the light page.
    static let shade = Zinc.pair(dark: (0, 0, 0), light: (0, 0, 0), opacity: 1, lightOpacity: 0.42)
}

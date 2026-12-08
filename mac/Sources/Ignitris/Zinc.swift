import SwiftUI
import AppKit

// Zinc, the look chosen on 8 December: near-black zinc in the dark, white cards on a pale zinc page in the light.
// Every colour in the app is written once, as its dark-mode value (`Color(hex:)`). Its light-mode partner is worked
// out here by one rule, so the two modes never drift apart:
//  • A grey keeps its role, not its brightness: the page stays the page (pale zinc), cards and controls turn white,
//    hairlines turn pale, and text turns dark. Muted text stays a readable mid grey.
//  • A dark tinted fill (the blue behind a flow band) becomes a pale tint of the same hue.
//  • A pastel accent made to glow on black (stage dots, chart lines) becomes a deeper, richer version that reads on white.
//  • Strong mid colours (the Ignitris blue) stay exactly as they are.
// The printed report and the share card are drawn on fixed paper, so they use `Color(fixed:)` and never change.

/// Which look the window takes: the Mac's own setting, or always dark, or always light.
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

    /// One colour, two looks.
    static func pair(dark: RGB, light: RGB, opacity: Double = 1, lightOpacity: Double? = nil) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            isDark(appearance)
                ? NSColor(srgbRed: dark.r, green: dark.g, blue: dark.b, alpha: opacity)
                : NSColor(srgbRed: light.r, green: light.g, blue: light.b, alpha: lightOpacity ?? opacity)
        })
    }

    // Lightness of a grey in the dark look → its lightness in the light look. Read across: the page (darkest) is pale
    // zinc, the cards and controls just above it are white, hairlines and hovers a light grey, text near black.
    private static let greys: [(Double, Double)] = [
        (0.000, 0.980), (0.045, 0.980), (0.058, 1.000), (0.130, 1.000), (0.160, 0.957), (0.215, 0.906),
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

    /// The light-look partner of a colour drawn for the dark look.
    static func light(_ c: RGB) -> RGB {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), l = (mx + mn) / 2, chroma = mx - mn
        if chroma < 0.075 {
            // A grey: zinc, with the faint cool cast of the dark one.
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
    /// A colour as drawn for the dark look; the light look takes its partner (see Zinc).
    init(hex: UInt32, opacity: Double = 1) {
        let d = Zinc.rgb(hex)
        self = Zinc.pair(dark: d, light: Zinc.light(d), opacity: opacity)
    }

    /// A colour chosen by hand for each look, for the few that carry the look itself: page, cards, edges, text.
    init(dark: UInt32, light: UInt32, opacity: Double = 1) {
        self = Zinc.pair(dark: Zinc.rgb(dark), light: Zinc.rgb(light), opacity: opacity)
    }

    /// A colour that never changes with the look: paper, the logo, a picture meant to be shared.
    init(fixed hex: UInt32, opacity: Double = 1) {
        let c = Zinc.rgb(hex)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: opacity)
    }

    /// The ink of the look: white on the dark page, near-black zinc on the light one. Hairlines and washes are this
    /// colour at a low opacity, so they read the same in both looks.
    static let fg = Zinc.pair(dark: (1, 1, 1), light: Zinc.rgb(0x09090B))

    /// Shadows: full strength in the dark, gentler on the light page where a soft one is enough.
    static let shade = Zinc.pair(dark: (0, 0, 0), light: (0, 0, 0), opacity: 1, lightOpacity: 0.42)
}

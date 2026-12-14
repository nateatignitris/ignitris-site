import SwiftUI
import AppKit
import CoreText

// Geist for text and numerals, Geist Mono for readouts and axis labels. Bundled under the SIL OFL
// (Resources/Fonts/OFL.txt) and registered process-scoped, so nothing is installed system-wide. Falls back to the
// system font if missing.

enum Typeface {
    /// Registers bundled fonts. Call once before the first window.
    static func register() {
        for name in ["Geist", "GeistMono"] {
            guard let url = fileURL(name) else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        available = NSFont(name: "Geist-Regular", size: 12) != nil || NSFontManager.shared.availableMembers(ofFontFamily: "Geist") != nil
    }

    nonisolated(unsafe) static var available = false
    nonisolated(unsafe) private static var cache: [String: Font] = [:]

    private static func fileURL(_ name: String) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts") { return u }
        if let u = Bundle.main.url(forResource: name, withExtension: "ttf") { return u }
        #if DEBUG
        // Development builds run from .build: mac/Sources/Ignitris/Typeface.swift → mac/Resources. Release builds only use
        // the bundled fonts.
        let mac = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let u = mac.appendingPathComponent("Resources/Fonts/\(name).ttf")
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
        #else
        return nil
        #endif
    }

    static func axis(_ w: Font.Weight) -> CGFloat {
        switch w {
        case .ultraLight: 200
        case .thin: 150
        case .light: 300
        case .medium: 500
        case .semibold: 600
        case .bold: 700
        case .heavy: 800
        case .black: 900
        default: 400
        }
    }

    /// Geist at `size` with `weight` on the 100…900 variation axis.
    static func font(_ size: CGFloat, weight: CGFloat, mono: Bool = false) -> Font {
        let key = "\(mono ? "m" : "s")\(size)-\(weight)"
        if let f = cache[key] { return f }
        guard available else {
            let f = Font.system(size: size, weight: weight >= 580 ? .semibold : weight >= 480 ? .medium : weight <= 320 ? .light : .regular,
                                design: mono ? .monospaced : .default)
            cache[key] = f
            return f
        }
        let base = NSFontDescriptor(fontAttributes: [.family: mono ? "Geist Mono" : "Geist"])
        let wght = 0x7767_6874 // 'wght'
        let d = base.addingAttributes([NSFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wght: weight]])
        let ns = NSFont(descriptor: d, size: size) ?? NSFont.systemFont(ofSize: size)
        let f = Font(ns as CTFont)
        cache[key] = f
        return f
    }
}

extension Font {
    /// App font: `Font.ig(15)`, `Font.ig(14, .medium)`, `Font.ig(11, mono: true)`.
    static func ig(_ size: CGFloat, _ weight: Font.Weight = .regular, mono: Bool = false) -> Font {
        Typeface.font(size, weight: Typeface.axis(weight), mono: mono)
    }
}

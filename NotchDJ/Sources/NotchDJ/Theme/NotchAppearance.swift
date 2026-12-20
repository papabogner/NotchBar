// Based on NotchBar (https://github.com/srisanthosh/NotchBar), GPLv3.
// Original copyright remains with the NotchBar authors. Notch DJ changes are under the same license.
import AppKit
import SwiftUI

/// How the collapsed notch is drawn. Expanded panel shape is shared.
enum NotchProfile: String, CaseIterable, Identifiable, Sendable {
    case classic, island, minimal, wide

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: return String(localized: "Classic")
        case .island: return String(localized: "Island")
        case .minimal: return String(localized: "Minimal Line")
        case .wide: return String(localized: "Wide")
        }
    }

    var blurb: String {
        switch self {
        case .classic: return String(localized: "Attached to the camera housing.")
        case .island: return String(localized: "A floating capsule below the top edge.")
        case .minimal: return String(localized: "A thin line when idle; grows with activity.")
        case .wide: return String(localized: "Spans the centre of the menu bar.")
        }
    }
}

/// Fill for the collapsed notch (and a matching tint for the open panel).
enum NotchFillMode: String, CaseIterable, Identifiable, Sendable {
    case black, custom, accent, template, gradient

    var id: String { rawValue }

    var title: String {
        switch self {
        case .black: return String(localized: "Black")
        case .custom: return String(localized: "Custom")
        case .accent: return String(localized: "Accent")
        case .template: return String(localized: "Template")
        case .gradient: return String(localized: "Gradient")
        }
    }
}

/// Stored RGBA for the custom notch colour.
struct NotchPaint: Equatable, Codable, Sendable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double

    static let black = NotchPaint(r: 0, g: 0, b: 0, a: 1)
    static let sample = NotchPaint(r: 0.12, g: 0.12, b: 0.14, a: 1)

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }

    var nsColor: NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    /// Relative luminance for picking light or dark content.
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    var prefersLightContent: Bool { luminance < 0.58 }

    init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    init(_ color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        r = Double(ns.redComponent)
        g = Double(ns.greenComponent)
        b = Double(ns.blueComponent)
        a = Double(ns.alphaComponent)
    }
}

/// Resolved colours for the closed notch and a soft panel tint.
@MainActor
struct NotchChrome: Equatable {
    var fill: Color
    var secondaryFill: Color
    var content: Color
    var border: Color
    var usesGradient: Bool

    static func resolve(prefs: DJPreferences, tokens: ThemeTokens) -> NotchChrome {
        let opacity = prefs.notchOpacity
        let paint: NotchPaint
        let secondary: NotchPaint
        var gradient = false
        switch prefs.notchFill {
        case .black:
            paint = .black
            secondary = .black
        case .custom:
            paint = prefs.notchCustomColor
            secondary = prefs.notchCustomColor
        case .accent:
            paint = NotchPaint(tokens.accent)
            secondary = NotchPaint(tokens.accent)
        case .template:
            paint = NotchPaint(tokens.panel)
            secondary = NotchPaint(tokens.header)
        case .gradient:
            paint = NotchPaint(tokens.header)
            secondary = NotchPaint(tokens.accent)
            gradient = true
        }
        let content = paint.prefersLightContent ? Color.white : Color.black.opacity(0.85)
        let border: Color = prefs.notchBorder
            ? tokens.accent.opacity(0.85)
            : Color.clear
        return NotchChrome(
            fill: paint.color.opacity(opacity),
            secondaryFill: secondary.color.opacity(opacity),
            content: content,
            border: border,
            usesGradient: gradient
        )
    }
}

extension NotchStyle {
    /// Gap between the top of the screen and an Island / Minimal pill.
    static let islandDrop: CGFloat = 7
    static let islandHeight: CGFloat = 30
    static let islandIdleWidth: CGFloat = 126
    static let islandActiveWidth: CGFloat = 168
    static let minimalIdleHeight: CGFloat = 3
    static let minimalIdleWidth: CGFloat = 64
    static let wideExtra: CGFloat = 96
}

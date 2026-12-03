import Foundation
import SwiftUI

// MARK: - Bobi's look
//
// Bobi is a bubble: a round, see-through coloured body with a rainbow rim, and two little
// bubbles rising from it now and then. Its colour is the user's (Settings › Bobi): one of the
// presets, any colour, or "rainbow", which slowly goes round the colour wheel.
//
// The proportions live here so the body (BotEngine), the outfits (BobiH) and the small icons
// drawn elsewhere agree.

enum BobiShape {
    /// Half-width and half-height of the body, in units of R (the bot's radius).
    static let rx: CGFloat = 1.0
    static let ry: CGFloat = 0.98
    /// 1 is an ellipse; lower values go towards a rounded square. Bobi is round.
    static let roundness: CGFloat = 1.0
}

enum BobiAppearance {
    static let key = "bobiBodyColor"
    static let rainbow = "rainbow"
    static let defaultHex = "#A78BFA"   // lavender

    struct Preset: Identifiable, Hashable {
        let id: String      // hex, or "rainbow"
        let name: String
    }

    static var presets: [Preset] {
        [
            Preset(id: "#A78BFA", name: String(localized: "bobi.color.lavender", defaultValue: "Lavender")),
            Preset(id: "#38BDF8", name: String(localized: "bobi.color.sky", defaultValue: "Sky")),
            Preset(id: "#34D399", name: String(localized: "bobi.color.mint", defaultValue: "Mint")),
            Preset(id: "#F472B6", name: String(localized: "bobi.color.blossom", defaultValue: "Blossom")),
            Preset(id: "#FACC15", name: String(localized: "bobi.color.lemon", defaultValue: "Lemon")),
            Preset(id: "#FB7185", name: String(localized: "bobi.color.coral", defaultValue: "Coral")),
            Preset(id: "#EF4444", name: String(localized: "bobi.color.red", defaultValue: "Red")),
            Preset(id: "#22D3EE", name: String(localized: "bobi.color.sea", defaultValue: "Sea")),
            Preset(id: rainbow, name: String(localized: "bobi.color.rainbow", defaultValue: "Rainbow")),
        ]
    }

    /// Read on every frame: kept in memory, written through `set`.
    nonisolated(unsafe) private static var current: String =
        UserDefaults.standard.string(forKey: key) ?? defaultHex

    static var value: String { current }

    static func set(_ value: String) {
        current = value
        UserDefaults.standard.set(value, forKey: key)
    }

    /// The body colour at time `t` (seconds): the chosen colour, or the rainbow's of the moment.
    static func rgb(at t: Double) -> (r: Double, g: Double, b: Double) {
        if current == rainbow { return hsl(hue: (t * 24).truncatingRemainder(dividingBy: 360), s: 0.85, l: 0.64) }
        return parse(current) ?? parse(defaultHex)!
    }

    static func color(at t: Double) -> Color {
        let c = rgb(at: t)
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    static func parse(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let n = UInt32(s, radix: 16) else { return nil }
        return (Double((n >> 16) & 255) / 255, Double((n >> 8) & 255) / 255, Double(n & 255) / 255)
    }

    static func hsl(hue: Double, s: Double, l: Double) -> (r: Double, g: Double, b: Double) {
        let a = s * min(l, 1 - l)
        func f(_ n: Double) -> Double {
            let k = (n + hue / 30).truncatingRemainder(dividingBy: 12)
            return l - a * max(min(k - 3, 9 - k, 1), -1)
        }
        return (f(0), f(8), f(4))
    }
}

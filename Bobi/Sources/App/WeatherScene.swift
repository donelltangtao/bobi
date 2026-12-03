import SwiftUI

// MARK: - Pixel weather scene
//
// A small pixel-art window on the Today page: rain slanting with the wind, snow, a sun whose
// rays blink, drifting clouds, wind streaks, lightning, the moon and stars at night.
// Drawn here from scratch (Canvas on a 2 pt pixel grid). Every particle's position is a pure
// function of time and its index, so there is no state to keep; the TimelineView only runs
// while Today is on screen (islandViewActive), so it costs nothing while hidden.

struct WeatherScene: View {
    let kind: WeatherKind
    let night: Bool
    /// km/h; above ~20 the rain slants and wind streaks pass.
    let wind: Int
    @Environment(\.islandViewActive) private var active

    private static let px: CGFloat = 2

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !active)) { timeline in
            Canvas(rendersAsynchronously: false) { ctx, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                draw(in: &ctx, size: size, t: t)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.06), lineWidth: 1))
        .accessibilityHidden(true)
    }

    // MARK: Drawing

    private func draw(in ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let px = Self.px
        let w = size.width, h = size.height
        let cols = Int(w / px), rows = Int(h / px)
        // Particle counts were tuned for a 90-pixel-wide scene; wider scenes get more.
        let density = max(1, Double(cols) / 90)

        // Sky
        let sky: [Color] = {
            if kind == .thunder { return [Color(hex: "#1B1D2A"), Color(hex: "#2A2D3E")] }
            if night { return [Color(hex: "#0B1026"), Color(hex: "#1A2247")] }
            switch kind {
            case .clear, .partly: return [Color(hex: "#3B82F6"), Color(hex: "#93C5FD")]
            case .snow, .fog: return [Color(hex: "#64748B"), Color(hex: "#CBD5E1")]
            case .rain, .showers: return [Color(hex: "#1E293B"), Color(hex: "#475569")]
            default: return [Color(hex: "#334155"), Color(hex: "#7C8DA6")]
            }
        }()
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: sky), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))

        func cell(_ x: Int, _ y: Int, _ color: Color) {
            guard x >= 0, y >= 0, x < cols, y < rows else { return }
            ctx.fill(Path(CGRect(x: CGFloat(x) * px, y: CGFloat(y) * px, width: px, height: px)), with: .color(color))
        }

        // Lightning: a white flash for a few frames every ~5 s, then the bolt.
        if kind == .thunder {
            let phase = t.truncatingRemainder(dividingBy: 5.3)
            if phase < 0.12 || (phase > 0.22 && phase < 0.3) {
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.55)))
                var x = Int(Double(cols) * 0.62)
                for y in 3..<max(4, rows - 4) {
                    cell(x, y, Color(hex: "#FDE68A"))
                    if y % 3 == 0 { x += (y / 3) % 2 == 0 ? 1 : -1 }
                }
            }
        }

        // Stars at night (clear or partly cloudy), twinkling.
        if night && (kind == .clear || kind == .partly) {
            for i in 0..<Int(18 * density) {
                let x = Int(hash(i, 11) * Double(cols)), y = Int(hash(i, 12) * Double(rows) * 0.6)
                let tw = 0.5 + 0.5 * sin(t * (1.5 + hash(i, 13) * 2) + Double(i))
                cell(x, y, .white.opacity(0.35 + 0.6 * tw))
            }
        }

        // Sun or moon, top left.
        if kind == .clear || kind == .partly {
            let cx = 9, cy = 7
            if night {
                disc(cx, cy, r: 4, Color(hex: "#F1F5F9"), cell)
                disc(cx + 2, cy - 1, r: 3, sky[0], cell)          // the bite of the crescent
            } else {
                disc(cx, cy, r: 4, Color(hex: "#FDE047"), cell)
                let on = Int(t * 2) % 2 == 0
                let ray = Color(hex: "#FACC15").opacity(on ? 1 : 0.45)
                for (dx, dy) in [(0, -7), (0, 7), (-7, 0), (7, 0), (-5, -5), (5, -5), (-5, 5), (5, 5)] {
                    cell(cx + dx, cy + dy, ray)
                    if on { cell(cx + dx + dx.signum(), cy + dy + dy.signum(), ray.opacity(0.6)) }
                }
            }
        }

        // Clouds drifting right; more and darker when it rains.
        let cloudCount: Int = {
            switch kind {
            case .clear: return night ? 0 : 1
            case .partly: return 2
            case .fog: return 0
            default: return Int(4 * density)
            }
        }()
        let cloudColor: Color = {
            switch kind {
            case .rain, .showers, .thunder: return Color(hex: "#64748B")
            case .drizzle, .cloudy: return Color(hex: "#CBD5E1")
            default: return Color(hex: "#F8FAFC")
            }
        }()
        let drift = 1.5 + Double(min(wind, 50)) / 12
        for i in 0..<cloudCount {
            let span = Double(cols + 24)
            let x = Int((hash(i, 21) * span + t * drift * (0.7 + hash(i, 22) * 0.6)).truncatingRemainder(dividingBy: span)) - 12
            let y = 1 + Int(hash(i, 23) * 6)
            cloud(x, y, cloudColor, cell)
        }

        // Fog: soft bands sliding.
        if kind == .fog {
            for b in 0..<4 {
                let y = rows / 5 * (b + 1)
                let off = Int(t * (2 + Double(b))) % cols
                for x in 0..<cols where (x + off + b * 7) % 11 < 7 {
                    cell(x, y, .white.opacity(0.35))
                    cell(x, y + 1, .white.opacity(0.2))
                }
            }
        }

        // Rain: 1×3 drops, slanting with the wind.
        if kind.isWet {
            let count = Int(Double(kind == .drizzle ? 14 : (kind == .showers || kind == .thunder ? 40 : 28)) * density)
            let slant = min(Double(wind) / 25, 1.6)
            let speed = kind == .drizzle ? 18.0 : 30.0
            for i in 0..<count {
                let len = Double(rows + 6)
                let y0 = (hash(i, 31) * len + t * speed * (0.8 + hash(i, 32) * 0.4)).truncatingRemainder(dividingBy: len) - 3
                let x0 = hash(i, 33) * Double(cols + 10) - slant * y0 * 0.5
                let drop = Color(hex: "#E0F2FE")
                for k in 0..<4 {
                    cell(Int(x0 - slant * Double(k) * 0.5), Int(y0) - k, drop.opacity(0.95 - Double(k) * 0.2))
                }
            }
        }

        // Snow: single flakes swaying down.
        if kind == .snow {
            for i in 0..<Int(26 * density) {
                let len = Double(rows + 2)
                let y = (hash(i, 41) * len + t * (5 + hash(i, 42) * 4)).truncatingRemainder(dividingBy: len)
                let x = hash(i, 43) * Double(cols) + sin(t * 1.3 + Double(i)) * 1.5 + Double(wind) / 10 * y / len * 4
                cell(Int(x), Int(y), .white.opacity(0.9))
            }
        }

        // Wind streaks when it blows.
        if wind >= 20 {
            for i in 0..<3 {
                let span = Double(cols + 20)
                let x = Int((hash(i, 51) * span + t * 26).truncatingRemainder(dividingBy: span)) - 10
                let y = 4 + Int(hash(i, 52) * Double(rows - 8))
                for k in 0..<(5 + i * 2) { cell(x + k, y, .white.opacity(0.18 + 0.05 * Double(k % 3))) }
            }
        }

        // Ground: a dark strip with grass, splashes where the rain lands.
        let ground = Color(hex: night ? "#14301F" : "#1F4D2B")
        for x in 0..<cols {
            cell(x, rows - 1, ground)
            cell(x, rows - 2, ground)
            if (x * 7) % 5 == 0 { cell(x, rows - 3, Color(hex: night ? "#1D4A2C" : "#2F7A3F")) }
        }
        if kind == .snow {
            for x in 0..<cols where (x * 3) % 4 != 0 { cell(x, rows - 2, .white.opacity(0.85)) }
        }
        if kind.isWet {
            for i in 0..<5 {
                let p = (t * 2.2 + hash(i, 61) * 3).truncatingRemainder(dividingBy: 1)
                guard p < 0.35 else { continue }
                let x = Int(hash(i, 62) * Double(cols) + floor(t * 2.2 + hash(i, 61) * 3) * 7) % max(cols, 1)
                cell(x - 1, rows - 3, Color(hex: "#BFDBFE").opacity(0.8))
                cell(x + 1, rows - 3, Color(hex: "#BFDBFE").opacity(0.8))
            }
        }
    }

    // MARK: Shapes

    private func disc(_ cx: Int, _ cy: Int, r: Int, _ color: Color, _ cell: (Int, Int, Color) -> Void) {
        for y in -r...r { for x in -r...r where x * x + y * y <= r * r + r / 2 { cell(cx + x, cy + y, color) } }
    }

    /// A 12×5 pixel cloud.
    private func cloud(_ x: Int, _ y: Int, _ color: Color, _ cell: (Int, Int, Color) -> Void) {
        let rows = ["   ####     ",
                    "  ######### ",
                    " ###########",
                    "############",
                    " ########## "]
        for (dy, row) in rows.enumerated() {
            for (dx, ch) in row.enumerated() where ch == "#" { cell(x + dx, y + dy, color) }
        }
        for dx in 1..<11 { cell(x + dx, y + 5, color.opacity(0.35)) }   // its shadow
    }

    /// A stable number in [0, 1) for particle `i` and stream `salt`.
    private func hash(_ i: Int, _ salt: Int) -> Double {
        var v = UInt64(truncatingIfNeeded: i &* 0x9E3779B1 &+ salt &* 0x85EBCA77)
        v ^= v >> 33; v &*= 0xff51afd7ed558ccd; v ^= v >> 33; v &*= 0xc4ceb9fe1a85ec53; v ^= v >> 33
        return Double(v % 10_000) / 10_000
    }
}

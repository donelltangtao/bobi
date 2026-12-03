// Bobi's app icon and menu bar icon, drawn from scratch with Core Graphics.
//
//   swift scripts/make-icons.swift            # writes Bobi/Assets.xcassets/{AppIcon,MenuBarIcon}
//
// The app icon: a night-blue macOS squircle, Bobi's lavender bubble in the middle (the same
// colours as BotEngine draws him), two little bubbles rising. The menu bar icon: a template
// image (black on transparent, macOS tints it), a ring with two eyes.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let assets = root.appendingPathComponent("Bobi/Assets.xcassets")

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}

func render(size: Int, draw: (CGContext, CGFloat) -> Void) -> Data {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // y down, like the app's drawing
    ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: 1, y: -1)
    draw(ctx, CGFloat(size))
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

func bobi(_ c: CGContext, cx: CGFloat, cy: CGFloat, R: CGFloat, body: UInt32 = 0xA78BFA) {
    let circle = CGPath(ellipseIn: CGRect(x: cx - R, y: cy - R * 0.98, width: 2 * R, height: 2 * R * 0.98), transform: nil)
    // body: see-through in the middle, deeper at the edge
    c.saveGState(); c.addPath(circle); c.clip()
    let grad = CGGradient(colorsSpace: nil, colors: [rgb(body, 0.55), rgb(body, 0.78), rgb(body, 1)] as CFArray, locations: [0, 0.62, 1])!
    c.drawRadialGradient(grad, startCenter: CGPoint(x: cx - R * 0.3, y: cy - R * 0.4), startRadius: R * 0.1,
                         endCenter: CGPoint(x: cx, y: cy), endRadius: R * 1.2, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
    // rainbow rim
    c.saveGState()
    c.addPath(circle); c.setLineWidth(R * 0.055); c.replacePathWithStrokedPath(); c.clip()
    let rim = CGGradient(colorsSpace: nil, colors: [rgb(0xC4B5FD), rgb(0xA5F3FC), rgb(0xFBCFE8)] as CFArray, locations: [0, 0.5, 1])!
    c.drawLinearGradient(rim, start: CGPoint(x: cx - R, y: cy - R), end: CGPoint(x: cx + R, y: cy + R), options: [])
    c.restoreGState()
    // eyes with a catch-light
    for s: CGFloat in [-1, 1] {
        let ex = cx + s * R * 0.34, ey = cy - R * 0.05
        c.setFillColor(rgb(0x1E1B2E))
        c.fillEllipse(in: CGRect(x: ex - R * 0.1, y: ey - R * 0.13, width: R * 0.2, height: R * 0.26))
        c.setFillColor(rgb(0xFFFFFF))
        c.fillEllipse(in: CGRect(x: ex + R * 0.035 - R * 0.035, y: ey - R * 0.05 - R * 0.035, width: R * 0.07, height: R * 0.07))
    }
    // blush
    c.setFillColor(rgb(0xFF6E96, 0.5))
    for s: CGFloat in [-1, 1] { c.fillEllipse(in: CGRect(x: cx + s * R * 0.56 - R * 0.14, y: cy + R * 0.16 - R * 0.08, width: R * 0.28, height: R * 0.16)) }
    // smile
    c.setStrokeColor(rgb(0x1E1B2E)); c.setLineWidth(R * 0.05); c.setLineCap(.round)
    c.addArc(center: CGPoint(x: cx, y: cy + R * 0.15), radius: R * 0.1, startAngle: .pi * 0.15, endAngle: .pi * 0.85, clockwise: false)
    c.strokePath()
}

func appIcon(_ c: CGContext, _ S: CGFloat) {
    // macOS icon grid: the shape is 824/1024 of the canvas, centred, corner ~185/1024
    let inset = S * 100 / 1024, side = S - 2 * inset, corner = S * 185 / 1024
    let shape = CGPath(roundedRect: CGRect(x: inset, y: inset, width: side, height: side), cornerWidth: corner, cornerHeight: corner, transform: nil)
    c.saveGState(); c.addPath(shape); c.clip()
    let bg = CGGradient(colorsSpace: nil, colors: [rgb(0x1E1B4B), rgb(0x0B0A1F)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(bg, start: CGPoint(x: S / 2, y: inset), end: CGPoint(x: S / 2, y: S - inset), options: [])
    // a few stars
    for (x, y, r) in [(0.27, 0.25, 0.006), (0.74, 0.3, 0.005), (0.22, 0.7, 0.004), (0.8, 0.72, 0.006), (0.62, 0.18, 0.004)] {
        c.setFillColor(rgb(0xFFFFFF, 0.55)); c.fillEllipse(in: CGRect(x: S * x, y: S * y, width: S * r * 2, height: S * r * 2))
    }
    bobi(c, cx: S * 0.5, cy: S * 0.55, R: S * 0.27)
    // two bubbles rising, top right
    c.setLineWidth(S * 0.012)
    c.setStrokeColor(rgb(0xC4B5FD, 0.95)); c.strokeEllipse(in: CGRect(x: S * 0.66, y: S * 0.2, width: S * 0.075, height: S * 0.075))
    c.setStrokeColor(rgb(0xC4B5FD, 0.7)); c.strokeEllipse(in: CGRect(x: S * 0.735, y: S * 0.13, width: S * 0.045, height: S * 0.045))
    c.restoreGState()
}

func menuBarIcon(_ c: CGContext, _ S: CGFloat) {
    // template: black only, macOS tints it for light and dark menu bars
    let R = S * 0.36, cx = S / 2, cy = S / 2
    c.setStrokeColor(rgb(0x000000)); c.setLineWidth(S * 0.11)
    c.strokeEllipse(in: CGRect(x: cx - R, y: cy - R, width: 2 * R, height: 2 * R))
    c.setFillColor(rgb(0x000000))
    for s: CGFloat in [-1, 1] { c.fillEllipse(in: CGRect(x: cx + s * R * 0.38 - S * 0.06, y: cy - S * 0.09, width: S * 0.12, height: S * 0.16)) }
}

// App icon: every size the asset catalog lists
let iconDir = assets.appendingPathComponent("AppIcon.appiconset")
for (base, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = base * scale
    let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
    try! render(size: px, draw: appIcon).write(to: iconDir.appendingPathComponent(name))
}
// Menu bar: 18 pt at 1×, 2×, 3×
let barDir = assets.appendingPathComponent("MenuBarIcon.imageset")
for (scale, name) in [(1, "menubar.png"), (2, "menubar@2x.png"), (3, "menubar@3x.png")] {
    try! render(size: 18 * scale, draw: menuBarIcon).write(to: barDir.appendingPathComponent(name))
}
print("icons written")

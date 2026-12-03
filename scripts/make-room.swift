// Bobi's room, drawn from scratch with Core Graphics: a flat night-time bedroom in Bobi's
// colours. Bobi naps on the bed, works at the desk, waits at the door; the window shows the
// weather, the frames on the wall are the connected tools (FlowHubRoom.swift draws all that).
//
//   swift scripts/make-room.swift     # writes Bobi/Assets.xcassets/Room/{BobiRoom.jpg, BobiRoomWindow.png}
//
// Everything sits where RoomArt (FlowHubRoom.swift) expects it, in points of a 1344 × 752
// picture; the files are drawn at 2×.
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let roomDir = root.appendingPathComponent("Bobi/Assets.xcassets/Room")
let W: CGFloat = 1344, H: CGFloat = 752, scale: CGFloat = 2

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}

func canvas(_ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: Int(W * scale), height: Int(H * scale), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: H * scale); ctx.scaleBy(x: scale, y: -scale)   // points, y down
    draw(ctx)
    return ctx.makeImage()!
}

func rr(_ r: CGRect, _ c: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil) }
func fill(_ c: CGContext, _ p: CGPath, _ col: CGColor) { c.addPath(p); c.setFillColor(col); c.fillPath() }
func linear(_ c: CGContext, _ p: CGPath, _ cols: [CGColor], from: CGPoint, to: CGPoint) {
    c.saveGState(); c.addPath(p); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: cols as CFArray, locations: nil)!, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
}
func glow(_ c: CGContext, at p: CGPoint, r: CGFloat, _ col: UInt32, _ a: CGFloat) {
    let g = CGGradient(colorsSpace: nil, colors: [rgb(col, a), rgb(col, 0)] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
}

// Fixed places (RoomArt)
let window = CGRect(x: 24, y: 80, width: 140, height: 345)
let screen = CGRect(x: 968, y: 269, width: 145, height: 88)
let clock = CGPoint(x: 668, y: 143)
let pot = CGPoint(x: 295, y: 231)
let door = CGRect(x: 1176, y: 52, width: 158, height: 590)
let frames = [433, 520, 607, 694, 780].map { CGRect(x: CGFloat($0), y: 232, width: 59, height: 79) }
let wallBottom: CGFloat = 540

let room = canvas { c in
    // back wall
    linear(c, CGPath(rect: CGRect(x: 0, y: 0, width: W, height: wallBottom), transform: nil),
           [rgb(0x262150), rgb(0x332B66)], from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: wallBottom))
    // bubble wallpaper: rings, sparse
    for i in 0..<46 {
        let x = CGFloat((i * 197) % 1300) + 20, y = CGFloat((i * 113) % 480) + 20
        let r = CGFloat(4 + (i * 7) % 9)
        c.setStrokeColor(rgb(0xA78BFA, 0.13)); c.setLineWidth(2)
        c.strokeEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }
    // skirting board
    fill(c, CGPath(rect: CGRect(x: 0, y: wallBottom - 14, width: W, height: 14), transform: nil), rgb(0x1E1A40))
    // floor: plum boards
    linear(c, CGPath(rect: CGRect(x: 0, y: wallBottom, width: W, height: H - wallBottom), transform: nil),
           [rgb(0x3A2A52), rgb(0x2A1E3D)], from: CGPoint(x: 0, y: wallBottom), to: CGPoint(x: 0, y: H))
    c.setStrokeColor(rgb(0x000000, 0.18)); c.setLineWidth(2)
    for i in 0..<9 { let y = wallBottom + CGFloat(i) * 26 + CGFloat(i * i) * 0.9; c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: W, y: y)) }
    c.strokePath()

    // window: a rounded frame (the glass itself is drawn live, through the mask)
    let frame = window.insetBy(dx: -14, dy: -14)
    fill(c, rr(frame, 34), rgb(0x8B6FE8))
    fill(c, rr(frame.insetBy(dx: 5, dy: 5), 30), rgb(0x6D55C9))
    fill(c, rr(window, 24), rgb(0x9FC3F5))
    fill(c, CGPath(rect: CGRect(x: frame.minX - 6, y: frame.maxY - 4, width: frame.width + 12, height: 14), transform: nil), rgb(0x8B6FE8)) // sill

    // shelf and pot (soil at `pot`)
    fill(c, rr(CGRect(x: pot.x - 70, y: pot.y + 46, width: 140, height: 12), 6), rgb(0x8B6FE8))
    for dx: CGFloat in [-50, 50] { fill(c, CGPath(rect: CGRect(x: pot.x + dx - 3, y: pot.y + 58, width: 6, height: 16), transform: nil), rgb(0x6D55C9)) }
    let potBody = CGMutablePath()
    potBody.move(to: CGPoint(x: pot.x - 30, y: pot.y)); potBody.addLine(to: CGPoint(x: pot.x + 30, y: pot.y))
    potBody.addLine(to: CGPoint(x: pot.x + 22, y: pot.y + 46)); potBody.addLine(to: CGPoint(x: pot.x - 22, y: pot.y + 46)); potBody.closeSubpath()
    fill(c, potBody, rgb(0xF59E8B))
    fill(c, rr(CGRect(x: pot.x - 34, y: pot.y - 8, width: 68, height: 12), 5), rgb(0xFB9F8A))
    fill(c, CGPath(ellipseIn: CGRect(x: pot.x - 26, y: pot.y - 6, width: 52, height: 9), transform: nil), rgb(0x4A2E25))

    // clock
    fill(c, CGPath(ellipseIn: CGRect(x: clock.x - 58, y: clock.y - 58, width: 116, height: 116), transform: nil), rgb(0x8B6FE8))
    fill(c, CGPath(ellipseIn: CGRect(x: clock.x - 50, y: clock.y - 50, width: 100, height: 100), transform: nil), rgb(0xF3EEFF))
    c.setFillColor(rgb(0x6D55C9))
    for k in 0..<12 {
        let a = CGFloat(k) / 12 * .pi * 2
        let p = CGPoint(x: clock.x + cos(a) * 40, y: clock.y + sin(a) * 40)
        c.fillEllipse(in: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
    }

    // the five frames (their insides are drawn live)
    for f in frames {
        fill(c, rr(f.insetBy(dx: -8, dy: -8), 6), rgb(0xC4B5FD))
        fill(c, rr(f, 3), rgb(0x1E1A40))
    }

    // rug
    fill(c, CGPath(ellipseIn: CGRect(x: 360, y: 600, width: 620, height: 120), transform: nil), rgb(0x5EEAD4, 0.28))
    fill(c, CGPath(ellipseIn: CGRect(x: 400, y: 612, width: 540, height: 96), transform: nil), rgb(0x5EEAD4, 0.22))

    // bed: a round bubbly mattress; Bobi's feet at (250, 452)
    fill(c, rr(CGRect(x: 28, y: 372, width: 26, height: 200), 13), rgb(0x8B6FE8))               // headboard post
    fill(c, rr(CGRect(x: 36, y: 380, width: 120, height: 92), 46), rgb(0x9D85F2))               // headboard
    fill(c, rr(CGRect(x: 40, y: 452, width: 400, height: 96), 44), rgb(0xA78BFA))              // mattress
    fill(c, rr(CGRect(x: 160, y: 460, width: 282, height: 92), 40), rgb(0x7C6BD6))             // blanket
    c.setStrokeColor(rgb(0xFFFFFF, 0.14)); c.setLineWidth(3)
    for i in 0..<5 { let x = CGFloat(190 + i * 54); c.strokeEllipse(in: CGRect(x: x, y: 482, width: 20, height: 20)) }
    fill(c, rr(CGRect(x: 60, y: 432, width: 110, height: 40), 20), rgb(0xF3EEFF))              // pillow
    for x: CGFloat in [60, 404] { fill(c, rr(CGRect(x: x, y: 545, width: 22, height: 22), 6), rgb(0x5B46B8)) } // feet

    // desk, lamp, computer (screen drawn live), stool; Bobi's feet at (962, 486)
    let deskTop: CGFloat = 372
    fill(c, rr(CGRect(x: 820, y: deskTop, width: 340, height: 18), 8), rgb(0xC4B5FD))
    fill(c, rr(CGRect(x: 1010, y: deskTop + 18, width: 140, height: 150), 10), rgb(0xA78BFA))   // drawers
    for k in 0..<3 { fill(c, rr(CGRect(x: 1062, y: deskTop + 44 + CGFloat(k) * 44, width: 36, height: 7), 3.5), rgb(0x6D55C9)) }
    fill(c, rr(CGRect(x: 836, y: deskTop + 18, width: 14, height: 150), 7), rgb(0xA78BFA))      // leg
    // computer
    fill(c, rr(screen.insetBy(dx: -9, dy: -9), 10), rgb(0xE5E7EB))
    fill(c, rr(screen, 4), rgb(0x111827))
    fill(c, CGPath(rect: CGRect(x: screen.midX - 10, y: screen.maxY + 9, width: 20, height: deskTop - screen.maxY - 9), transform: nil), rgb(0xD1D5DB))
    fill(c, rr(CGRect(x: screen.midX - 34, y: deskTop - 6, width: 68, height: 7), 3), rgb(0xD1D5DB))
    // lamp with its warm light
    c.saveGState(); glow(c, at: CGPoint(x: 880, y: 300), r: 190, 0xFDBA74, 0.30); c.restoreGState()
    fill(c, rr(CGRect(x: 860, y: deskTop - 8, width: 40, height: 8), 4), rgb(0xFB923C))
    fill(c, CGPath(rect: CGRect(x: 877, y: 300, width: 6, height: deskTop - 300), transform: nil), rgb(0xFB923C))
    let shade = CGMutablePath()
    shade.move(to: CGPoint(x: 852, y: 300)); shade.addLine(to: CGPoint(x: 908, y: 300))
    shade.addLine(to: CGPoint(x: 894, y: 268)); shade.addLine(to: CGPoint(x: 866, y: 268)); shade.closeSubpath()
    fill(c, shade, rgb(0xFDBA74))
    // round stool
    fill(c, CGPath(rect: CGRect(x: 956, y: 500, width: 12, height: 60), transform: nil), rgb(0x6D55C9))
    fill(c, CGPath(ellipseIn: CGRect(x: 922, y: 486, width: 80, height: 24), transform: nil), rgb(0x5EEAD4))
    fill(c, CGPath(ellipseIn: CGRect(x: 932, y: 552, width: 60, height: 12), transform: nil), rgb(0x6D55C9))

    // door: rounded top, a porthole; Bobi waits in front at (1112, 648)
    let doorPath = CGMutablePath()
    doorPath.move(to: CGPoint(x: door.minX, y: door.maxY))
    doorPath.addLine(to: CGPoint(x: door.minX, y: door.minY + door.width / 2))
    doorPath.addArc(center: CGPoint(x: door.midX, y: door.minY + door.width / 2), radius: door.width / 2, startAngle: .pi, endAngle: 0, clockwise: false)
    doorPath.addLine(to: CGPoint(x: door.maxX, y: door.maxY)); doorPath.closeSubpath()
    c.saveGState(); c.translateBy(x: 0, y: 0)
    fill(c, doorPath, rgb(0x8B6FE8))
    c.restoreGState()
    let inner = CGMutablePath()
    let d2 = door.insetBy(dx: 12, dy: 12)
    inner.move(to: CGPoint(x: d2.minX, y: door.maxY))
    inner.addLine(to: CGPoint(x: d2.minX, y: d2.minY + d2.width / 2))
    inner.addArc(center: CGPoint(x: d2.midX, y: d2.minY + d2.width / 2), radius: d2.width / 2, startAngle: .pi, endAngle: 0, clockwise: false)
    inner.addLine(to: CGPoint(x: d2.maxX, y: door.maxY)); inner.closeSubpath()
    fill(c, inner, rgb(0x6D55C9))
    fill(c, CGPath(ellipseIn: CGRect(x: door.midX - 34, y: door.minY + 64, width: 68, height: 68), transform: nil), rgb(0xC4B5FD))
    fill(c, CGPath(ellipseIn: CGRect(x: door.midX - 26, y: door.minY + 72, width: 52, height: 52), transform: nil), rgb(0x9FC3F5))
    fill(c, CGPath(ellipseIn: CGRect(x: door.minX + 22, y: door.midY + 20, width: 16, height: 16), transform: nil), rgb(0xFDBA74)) // knob

    // a soft vignette
    let v = CGGradient(colorsSpace: nil, colors: [rgb(0x000000, 0), rgb(0x000000, 0.35)] as CFArray, locations: [0.55, 1])!
    c.drawRadialGradient(v, startCenter: CGPoint(x: W / 2, y: H * 0.45), startRadius: 0, endCenter: CGPoint(x: W / 2, y: H * 0.45), endRadius: W * 0.62, options: [.drawsAfterEndLocation])
}

// The window mask: opaque where the glass is
let mask = canvas { c in fill(c, rr(window, 24), rgb(0xFFFFFF)) }

let jpg = NSBitmapImageRep(cgImage: room).representation(using: .jpeg, properties: [.compressionFactor: 0.88])!
try! jpg.write(to: roomDir.appendingPathComponent("BobiRoom.imageset/BobiRoom.jpg"))
let png = NSBitmapImageRep(cgImage: mask).representation(using: .png, properties: [:])!
try! png.write(to: roomDir.appendingPathComponent("BobiRoomWindow.imageset/BobiRoomWindow.png"))
print("room written")

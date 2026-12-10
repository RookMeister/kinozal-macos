// Draws КиноЗал's icon: `swift scripts/icon/render.swift <folder>` writes art.png (the Icon Composer layer for
// VideoLib/Resources/KinoZal.icon), mark.png (the small tile used inside the app) and preview.png (the whole icon).

import AppKit
import CoreGraphics

// Variant 5, dark: a cream curved screen over two rows of orange seats. Coordinates in a 112-unit tile.
let cream = CGColor(red: 1.0, green: 0.957, blue: 0.886, alpha: 1)
let orange = CGColor(red: 1.0, green: 0.541, blue: 0.122, alpha: 1)
let orangeDeep = CGColor(red: 0.85, green: 0.40, blue: 0.08, alpha: 1)
let bgTop = CGColor(red: 0.102, green: 0.078, blue: 0.063, alpha: 1)
let bgBottom = CGColor(red: 0.043, green: 0.043, blue: 0.051, alpha: 1)

func glyph(_ c: CGContext, _ s: CGFloat) {
    // y grows downward in the design; flip.
    c.saveGState()
    let k: CGFloat = 0.84
    c.translateBy(x: 56 * s * (1 - k), y: 112 * s - 56 * s * (1 - k) + 2 * s)
    c.scaleBy(x: s * k, y: -s * k)
    let screen = CGMutablePath()
    screen.move(to: CGPoint(x: 18, y: 27))
    screen.addQuadCurve(to: CGPoint(x: 94, y: 27), control: CGPoint(x: 56, y: 13))
    screen.addLine(to: CGPoint(x: 92, y: 47))
    screen.addQuadCurve(to: CGPoint(x: 20, y: 47), control: CGPoint(x: 56, y: 36))
    screen.closeSubpath()
    // Warm light from the screen falling on the hall: a soft oval glow under the seats.
    c.saveGState()
    // Centred on the seats and fading out before it reaches the screen, so only the hall is lit.
    c.translateBy(x: 56, y: 74)
    c.scaleBy(x: 1.3, y: 0.78)
    let glow = CGGradient(colorsSpace: nil, colors: [
        CGColor(red: 1.0, green: 0.72, blue: 0.36, alpha: 0.58),
        CGColor(red: 1.0, green: 0.56, blue: 0.16, alpha: 0.22),
        CGColor(red: 1.0, green: 0.56, blue: 0.16, alpha: 0.0),
    ] as CFArray, locations: [0, 0.5, 1])!
    c.drawRadialGradient(glow, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 40, options: [])
    c.restoreGState()

    c.addPath(screen); c.setFillColor(cream); c.fillPath()
    // ▶ in the middle of the screen, a little rounded.
    let play = CGMutablePath()
    play.move(to: CGPoint(x: 52.5, y: 24.5))
    play.addLine(to: CGPoint(x: 61.5, y: 30))
    play.addLine(to: CGPoint(x: 52.5, y: 35.5))
    play.closeSubpath()
    c.addPath(play)
    c.setLineJoin(.round); c.setLineWidth(2.2)
    c.setFillColor(orange); c.setStrokeColor(orange)
    c.drawPath(using: .fillStroke)
    // A seat: a backrest arched at the top, the cushion a little wider under it.
    func seats(y: CGFloat, w: CGFloat, h: CGFloat, gap: CGFloat, color: CGColor) {
        let total = 4 * w + 3 * gap
        var x = (112 - total) / 2
        for _ in 0..<4 {
            // Backrest: a tall rounded block; armrests-and-cushion: a wider, lower bar joined to it.
            c.addPath(CGPath(roundedRect: CGRect(x: x + w * 0.14, y: y, width: w * 0.72, height: h * 0.78), cornerWidth: w * 0.26, cornerHeight: w * 0.26, transform: nil))
            c.addPath(CGPath(roundedRect: CGRect(x: x, y: y + h * 0.52, width: w, height: h * 0.48), cornerWidth: w * 0.16, cornerHeight: w * 0.16, transform: nil))
            x += w + gap
        }
        c.setFillColor(color); c.fillPath()
    }
    seats(y: 60, w: 15, h: 14, gap: 5, color: orange)
    seats(y: 79, w: 17.5, h: 16, gap: 4.5, color: orangeDeep)
    c.restoreGState()
}

func png(_ size: Int, _ path: String, draw: (CGContext, CGFloat) -> Void) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(c, CGFloat(size))
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func tile(_ c: CGContext, _ size: CGFloat) {
    let r = CGRect(x: 0, y: 0, width: size, height: size)
    c.addPath(CGPath(roundedRect: r, cornerWidth: size * 0.225, cornerHeight: size * 0.225, transform: nil))
    c.clip()
    let g = CGGradient(colorsSpace: nil, colors: [bgTop, bgBottom] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(g, start: CGPoint(x: 0, y: size), end: CGPoint(x: 0, y: 0), options: [])
}

let out = CommandLine.arguments[1]
// The Icon Composer layer: the glyph alone (the .icon draws the dark fill and the squircle).
png(1024, out + "/art.png") { c, size in glyph(c, size / 112) }
// The in-app mark (settings, onboarding, watch sheet): a small dark tile with the glyph, readable on light and dark.
png(256, out + "/mark.png") { c, size in tile(c, size); glyph(c, size / 112) }
// A preview of the whole icon.
png(1024, out + "/preview.png") { c, size in tile(c, size); glyph(c, size / 112) }

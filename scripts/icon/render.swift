// Draws КиноЗал's icon: `swift scripts/icon/render.swift <folder>` writes art.png (the Icon Composer layer for
// VideoLib/Resources/KinoZal.icon), mark.png (the small tile used inside the app) and preview.png (the whole icon).

import AppKit
import CoreGraphics

// The projector's beam: an orange stem with a bright lens on it, two beams of light fanning out to the right as the
// arms of a К. Coordinates in a 112-unit tile, y down.
let cream = CGColor(red: 1.0, green: 0.957, blue: 0.886, alpha: 1)
let orange = CGColor(red: 1.0, green: 0.541, blue: 0.122, alpha: 1)
let orangeLight = CGColor(red: 1.0, green: 0.70, blue: 0.30, alpha: 1)
let bgTop = CGColor(red: 0.102, green: 0.078, blue: 0.063, alpha: 1)
let bgBottom = CGColor(red: 0.043, green: 0.043, blue: 0.051, alpha: 1)

func glyph(_ c: CGContext, _ s: CGFloat) {
    c.saveGState()
    c.translateBy(x: 0, y: 112 * s)
    c.scaleBy(x: s, y: -s)
    let lens = CGPoint(x: 42, y: 56)
    // A beam: a wedge from the lens, bright at it and fading out towards the edge.
    func beam(_ a: CGPoint, _ b: CGPoint) {
        c.saveGState()
        let wedge = CGMutablePath()
        wedge.move(to: lens); wedge.addLine(to: a); wedge.addLine(to: b); wedge.closeSubpath()
        c.addPath(wedge); c.clip()
        let fade = CGGradient(colorsSpace: nil, colors: [orangeLight, CGColor(red: 1, green: 0.55, blue: 0.15, alpha: 0.05)] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(fade, start: lens, end: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), options: [])
        c.restoreGState()
    }
    beam(CGPoint(x: 80, y: 14), CGPoint(x: 96, y: 28))
    beam(CGPoint(x: 96, y: 84), CGPoint(x: 80, y: 98))
    // The lens's glow.
    let glow = CGGradient(colorsSpace: nil, colors: [CGColor(red: 1, green: 0.62, blue: 0.2, alpha: 0.7), CGColor(red: 1, green: 0.55, blue: 0.15, alpha: 0)] as CFArray, locations: [0, 1])!
    c.drawRadialGradient(glow, startCenter: lens, startRadius: 0, endCenter: lens, endRadius: 22, options: [])
    // The stem, then the lens on it.
    c.addPath(CGPath(roundedRect: CGRect(x: 24, y: 20, width: 16, height: 72), cornerWidth: 8, cornerHeight: 8, transform: nil))
    c.setFillColor(orange); c.fillPath()
    c.addEllipse(in: CGRect(x: lens.x - 6, y: lens.y - 6, width: 12, height: 12))
    c.setFillColor(cream); c.fillPath()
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

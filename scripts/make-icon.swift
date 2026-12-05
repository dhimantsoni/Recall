// Renders Recall's app icon (swipe card) to a 1024×1024 opaque PNG.
// Usage: swift scripts/make-icon.swift Recall/Assets.xcassets/AppIcon.appiconset/AppIcon.png

import AppKit
import CoreGraphics

let size: CGFloat = 1024
let s = size / 120 // design grid is 120×120

func color(_ hex: UInt32) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: 1
    )
}

let ctx = CGContext(
    data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
)!
// Top-left origin, design units.
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: s, y: -s)

// Background: full bleed (iOS applies the corner mask itself).
ctx.setFillColor(color(0x085041))
ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 120))

// Swipe arc.
ctx.setStrokeColor(color(0x5DCAA5))
ctx.setLineWidth(5)
ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: 22, y: 86))
ctx.addQuadCurve(to: CGPoint(x: 98, y: 86), control: CGPoint(x: 60, y: 108))
ctx.strokePath()

// Card, tilted 10° around its center.
ctx.saveGState()
ctx.translateBy(x: 60, y: 53)
ctx.rotate(by: 10 * .pi / 180)
ctx.translateBy(x: -60, y: -53)
ctx.setFillColor(color(0xE1F5EE))
ctx.addPath(CGPath(roundedRect: CGRect(x: 36, y: 22, width: 48, height: 62), cornerWidth: 9, cornerHeight: 9, transform: nil))
ctx.fillPath()
ctx.setFillColor(color(0x1D9E75))
ctx.addPath(CGPath(roundedRect: CGRect(x: 46, y: 44, width: 30, height: 4), cornerWidth: 2, cornerHeight: 2, transform: nil))
ctx.fillPath()
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try rep.representation(using: .png, properties: [:])!.write(to: out)
print("Wrote \(out.path)")

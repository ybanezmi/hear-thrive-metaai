// Draws the app icon: swift design/app-icon.swift ios/HearThrive/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments[1]
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

// Background: HT accent green, lighter at the top. Full bleed; iOS applies the mask.
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgb(0x2E8A4E), rgb(0x175A30)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size), end: CGPoint(x: 0, y: 0), options: [])

// Speech bubble (y is up in this context).
let bubble = CGRect(x: 196, y: 300, width: 632, height: 470)
let path = CGMutablePath()
path.addRoundedRect(in: bubble, cornerWidth: 150, cornerHeight: 150)
// Tail at the bottom left.
path.move(to: CGPoint(x: 300, y: 330))
path.addLine(to: CGPoint(x: 250, y: 190))
path.addLine(to: CGPoint(x: 430, y: 310))
path.closeSubpath()
ctx.setFillColor(rgb(0xFFFFFF))
ctx.addPath(path)
ctx.fillPath()

// Three lines of text, each shorter: simpler words.
ctx.setFillColor(rgb(0x1F6B3A))
let lineX: CGFloat = 300, lineH: CGFloat = 56
for (i, width) in [424, 330, 200].enumerated() {
    let y = 640 - CGFloat(i) * 104
    ctx.addPath(CGPath(roundedRect: CGRect(x: lineX, y: y, width: CGFloat(width), height: lineH), cornerWidth: 28, cornerHeight: 28, transform: nil))
}
ctx.fillPath()

// A small leaf growing from the bubble's top right: thrive.
let leaf = CGMutablePath()
let base = CGPoint(x: 742, y: 742)
let tip = CGPoint(x: 878, y: 878)
leaf.move(to: base)
leaf.addQuadCurve(to: tip, control: CGPoint(x: 720, y: 900))
leaf.addQuadCurve(to: base, control: CGPoint(x: 900, y: 720))
ctx.setFillColor(rgb(0x9BE7B5))
ctx.addPath(leaf)
ctx.fillPath()
// Leaf vein.
ctx.setStrokeColor(rgb(0x1F6B3A))
ctx.setLineWidth(14)
ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: 768, y: 768))
ctx.addLine(to: CGPoint(x: 850, y: 850))
ctx.strokePath()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))

// Builds the 1024px App Store icon from the high-resolution approved artwork:
// swift design/app-icon.swift ios/HearThrive/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import AppKit

let size: CGFloat = 1024
let sourceURL = URL(fileURLWithPath: "design/hearthrive-icon-source.png")
let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
guard let source = NSImage(contentsOf: sourceURL) else {
    fatalError("Missing design/hearthrive-icon-source.png")
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                           isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
source.draw(in: CGRect(x: 0, y: 0, width: size, height: size),
            from: CGRect(origin: .zero, size: source.size), operation: .copy, fraction: 1)
NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("Could not encode app icon")
}
try png.write(to: outputURL)

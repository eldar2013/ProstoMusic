import AppKit
import Foundation

let output = "ProstoMusic/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
let directory = URL(fileURLWithPath: output).deletingLastPathComponent()
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

let size = 1024
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = graphics
graphics.imageInterpolation = .high

let rect = CGRect(x: 0, y: 0, width: size, height: size)
let gradient = NSGradient(colors: [
    NSColor(calibratedRed: 0.055, green: 0.075, blue: 0.14, alpha: 1),
    NSColor(calibratedRed: 0.22, green: 0.12, blue: 0.48, alpha: 1),
    NSColor(calibratedRed: 0.02, green: 0.48, blue: 0.55, alpha: 1)
])!
gradient.draw(in: rect, angle: 35)

NSColor.white.withAlphaComponent(0.10).setFill()
NSBezierPath(ovalIn: CGRect(x: 520, y: 550, width: 650, height: 650)).fill()
NSColor(calibratedRed: 1, green: 0.53, blue: 0.30, alpha: 0.28).setFill()
NSBezierPath(ovalIn: CGRect(x: -230, y: -230, width: 760, height: 760)).fill()

let config = NSImage.SymbolConfiguration(pointSize: 510, weight: .black)
let symbol = NSImage(systemSymbolName: "music.note", accessibilityDescription: "ProstoMusic")!
    .withSymbolConfiguration(config)!
    .withSymbolConfiguration(.init(hierarchicalColor: .white))!
symbol.draw(in: CGRect(x: 220, y: 220, width: 585, height: 585))

NSGraphicsContext.restoreGraphicsState()
let png = bitmap.representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: output))
print("Generated \(output)")

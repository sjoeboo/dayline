// Renders the placeholder app icon (prompt 18): a checkmark over a horizon line, the "day line".
// Usage: swift scripts/make-icon.swift App/Resources/Assets.xcassets/AppIcon.appiconset
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum Variant { case light, dark, tinted, mac }

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func render(_ variant: Variant, size: Int) -> CGImage {
    let s = CGFloat(size)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: s / 1024, y: s / 1024)
    // Draw in a top-left 1024 space.
    ctx.translateBy(x: 0, y: 1024)
    ctx.scaleBy(x: 1, y: -1)

    var canvas = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    if variant == .mac {
        // macOS icon grid: 824×824 body, continuous-ish corners, soft shadow.
        canvas = CGRect(x: 100, y: 100, width: 824, height: 824)
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: color(0x000000, 0.3))
        ctx.addPath(CGPath(roundedRect: canvas, cornerWidth: 185, cornerHeight: 185, transform: nil))
        ctx.setFillColor(color(0x000000))
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.addPath(CGPath(roundedRect: canvas, cornerWidth: 185, cornerHeight: 185, transform: nil))
        ctx.clip()
    }

    // Background.
    let colors: [CGColor]
    switch variant {
    case .light, .mac: colors = [color(0x34C759), color(0x0F9D8C)]
    case .dark: colors = [color(0x1C1C1E), color(0x000000)]
    case .tinted: colors = [color(0x000000), color(0x000000)]
    }
    let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(
        gradient, start: CGPoint(x: canvas.minX, y: canvas.minY), end: CGPoint(x: canvas.maxX, y: canvas.maxY),
        options: [])

    // Glyph, laid out on the full 1024 square, then fitted into the canvas.
    ctx.saveGState()
    ctx.translateBy(x: canvas.minX, y: canvas.minY)
    ctx.scaleBy(x: canvas.width / 1024, y: canvas.height / 1024)
    let glyph: CGColor
    let line: CGColor
    switch variant {
    case .light, .mac:
        glyph = color(0xFFFFFF)
        line = color(0xFFFFFF, 0.75)
    case .dark:
        glyph = color(0x30D158)
        line = color(0x30D158, 0.7)
    case .tinted:
        glyph = color(0xFFFFFF)
        line = color(0xFFFFFF, 0.6)
    }
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    // Checkmark.
    ctx.setStrokeColor(glyph)
    ctx.setLineWidth(96)
    ctx.move(to: CGPoint(x: 300, y: 500))
    ctx.addLine(to: CGPoint(x: 450, y: 650))
    ctx.addLine(to: CGPoint(x: 730, y: 330))
    ctx.strokePath()
    // The day line.
    ctx.setStrokeColor(line)
    ctx.setLineWidth(48)
    ctx.move(to: CGPoint(x: 230, y: 790))
    ctx.addLine(to: CGPoint(x: 794, y: 790))
    ctx.strokePath()
    ctx.restoreGState()
    return ctx.makeImage()!
}

func write(_ image: CGImage, to url: URL) {
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
var images: [[String: Any]] = []
for (variant, name, appearance) in [
    (Variant.light, "icon-ios.png", nil), (.dark, "icon-ios-dark.png", "dark"), (.tinted, "icon-ios-tinted.png", "tinted"),
] as [(Variant, String, String?)] {
    write(render(variant, size: 1024), to: folder.appendingPathComponent(name))
    var entry: [String: Any] = ["filename": name, "idiom": "universal", "platform": "ios", "size": "1024x1024"]
    if let appearance { entry["appearances"] = [["appearance": "luminosity", "value": appearance]] }
    images.append(entry)
}
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon-mac-\(points)@\(scale)x.png"
        write(render(.mac, size: points * scale), to: folder.appendingPathComponent(name))
        images.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)"])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let data = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try data.write(to: folder.appendingPathComponent("Contents.json"))
print("Wrote \(images.count) icons to \(folder.path)")

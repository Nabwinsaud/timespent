// Draws the 1024 px app icon: a sun half below the horizon, day above and night below.
// Usage: swift scripts/render-icon.swift out.png
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func gradient(_ colors: [CGColor], from: CGFloat, to: CGFloat) {
    context.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!,
                               start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to), options: [])
}

// macOS icon grid: an 824 pt body centred in 1024.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)
let horizon: CGFloat = 440
let sun = CGRect(x: 312, y: horizon - 200, width: 400, height: 400)

context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.4))
context.addPath(shape)
context.setFillColor(color(0x2A1C6B))
context.fillPath()
context.setShadow(offset: .zero, blur: 0, color: nil)
context.addPath(shape)
context.clip()

// Sky.
context.saveGState()
context.clip(to: CGRect(x: 100, y: horizon, width: 824, height: 924 - horizon))
gradient([color(0x6A4CE2), color(0xEE6A6A), color(0xFFB45C)], from: 924, to: horizon)
context.setShadow(offset: .zero, blur: 120, color: color(0xFFE9B0, 0.9))
context.setFillColor(color(0xFFF3D6))
context.fillEllipse(in: sun)
context.restoreGState()

// Night, with the sun's reflection as shrinking bars, like the bars of a day.
context.saveGState()
context.clip(to: CGRect(x: 100, y: 100, width: 824, height: horizon - 100))
gradient([color(0x3B2A92), color(0x150D3D)], from: horizon, to: 100)
for (index, width) in [400.0, 290, 180].enumerated() {
    context.setFillColor(color(0xFFB45C, 0.95 - CGFloat(index) * 0.22))
    context.addPath(CGPath(roundedRect: CGRect(x: 512 - width / 2, y: horizon - 78 - CGFloat(index) * 76, width: width, height: 38),
                           cornerWidth: 19, cornerHeight: 19, transform: nil))
    context.fillPath()
}
context.restoreGState()

let image = NSBitmapImageRep(cgImage: context.makeImage()!)
try image.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))

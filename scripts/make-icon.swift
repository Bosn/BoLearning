import AppKit
import CoreGraphics

// Draw at the native pixel size of each icon representation.
let iconset = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: CGFloat(pixels) / 100, y: CGFloat(pixels) / 100)
        let tile = CGPath(roundedRect: CGRect(x: 7, y: 7, width: 86, height: 86), cornerWidth: 19, cornerHeight: 19, transform: nil)
        ctx.addPath(tile)
        ctx.clip()
        let gradient = CGGradient(colorsSpace: space, colors: [NSColor(srgbRed: 0.035, green: 0.21, blue: 0.20, alpha: 1).cgColor,
            NSColor(srgbRed: 0.17, green: 0.52, blue: 0.43, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 10, y: 8), end: CGPoint(x: 80, y: 92), options: [])
        let cream = NSColor(srgbRed: 0.99, green: 0.95, blue: 0.82, alpha: 1).cgColor
        ctx.setFillColor(cream)
        for mirrored in [false, true] {
            ctx.saveGState()
            if mirrored { ctx.translateBy(x: 100, y: 0); ctx.scaleBy(x: -1, y: 1) }
            ctx.beginPath()
            ctx.move(to: CGPoint(x: 22, y: 57))
            ctx.addQuadCurve(to: CGPoint(x: 48, y: 48), control: CGPoint(x: 34, y: 58))
            ctx.addLine(to: CGPoint(x: 48, y: 26))
            ctx.addQuadCurve(to: CGPoint(x: 22, y: 34), control: CGPoint(x: 37, y: 34))
            ctx.closePath()
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.setStrokeColor(cream)
        ctx.setLineWidth(2.2)
        ctx.move(to: CGPoint(x: 44, y: 65))
        ctx.addLine(to: CGPoint(x: 56, y: 71))
        ctx.addLine(to: CGPoint(x: 64, y: 64))
        ctx.strokePath()
        for (x, y) in [(44, 65), (56, 71), (64, 64)] {
            ctx.fillEllipse(in: CGRect(x: CGFloat(x)-3, y: CGFloat(y)-3, width: 6, height: 6))
        }
        let suffix = scale == 1 ? "" : "@2x"
        let path = iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: path)
    }
}

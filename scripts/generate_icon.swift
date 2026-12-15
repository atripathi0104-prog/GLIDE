import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output-icns-path>\n", stderr)
    exit(1)
}

let outputICNS = URL(fileURLWithPath: CommandLine.arguments[1])

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    let rect = CGRect(x: 0, y: 0, width: size, height: size)
    let inset = size * 0.08
    let iconRect = rect.insetBy(dx: inset, dy: inset)
    let corner = size * 0.22
    let bgPath = CGPath(roundedRect: iconRect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colors = [
        CGColor(red: 0.04, green: 0.07, blue: 0.16, alpha: 1.0),
        CGColor(red: 0.05, green: 0.16, blue: 0.30, alpha: 1.0),
        CGColor(red: 0.06, green: 0.56, blue: 0.78, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: 0, y: size),
            end: CGPoint(x: size, y: 0),
            options: []
        )
    }

    let glowColors = [
        CGColor(red: 0.22, green: 0.85, blue: 0.98, alpha: 0.45),
        CGColor(red: 0.22, green: 0.85, blue: 0.98, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: size * 0.62, y: size * 0.62),
            startRadius: 0,
            endCenter: CGPoint(x: size * 0.62, y: size * 0.62),
            endRadius: size * 0.45,
            options: []
        )
    }
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.setStrokeColor(CGColor(red: 0.45, green: 0.90, blue: 1.0, alpha: 0.45))
    ctx.setLineWidth(max(1.0, size * 0.015))
    ctx.strokePath()
    ctx.restoreGState()

    let plane = CGMutablePath()
    plane.move(to: CGPoint(x: size * 0.74, y: size * 0.72))
    plane.addLine(to: CGPoint(x: size * 0.23, y: size * 0.52))
    plane.addLine(to: CGPoint(x: size * 0.46, y: size * 0.44))
    plane.addLine(to: CGPoint(x: size * 0.54, y: size * 0.22))
    plane.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.02), blur: size * 0.06, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
    ctx.addPath(plane)
    ctx.setFillColor(CGColor(red: 0.96, green: 0.99, blue: 1.0, alpha: 0.98))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.move(to: CGPoint(x: size * 0.74, y: size * 0.72))
    ctx.addLine(to: CGPoint(x: size * 0.46, y: size * 0.44))
    ctx.setStrokeColor(CGColor(red: 0.14, green: 0.55, blue: 0.78, alpha: 0.65))
    ctx.setLineWidth(max(1.0, size * 0.018))
    ctx.strokePath()
    ctx.restoreGState()

    guard let image = ctx.makeImage() else { return nil }
    let mutable = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(mutable, UTType.png.identifier as CFString, 1, nil) else {
        return nil
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return mutable as Data
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    data.append(Data(bytes: &be, count: 4))
}

let chunksSpec: [(String, Int)] = [
    ("icp4", 16),
    ("ic11", 32),
    ("icp5", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024)
]

var body = Data()
for (tag, px) in chunksSpec {
    if let png = renderIcon(pixelSize: px), let tagData = tag.data(using: .ascii), tagData.count == 4 {
        body.append(tagData)
        appendUInt32BE(UInt32(8 + png.count), to: &body)
        body.append(png)
    }
}

var icns = Data("icns".utf8)
appendUInt32BE(UInt32(8 + body.count), to: &icns)
icns.append(body)

try FileManager.default.createDirectory(at: outputICNS.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outputICNS, options: .atomic)

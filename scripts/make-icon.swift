#!/usr/bin/env swift
//
// Renders Mirage's app icon: a solid amber display in front of a dashed
// "virtual" one, on a charcoal rounded square. Solid colours only. Writes
// every size an .icns needs into the iconset directory given as the first
// argument.
//
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let charcoal = CGColor(srgbRed: 0.13, green: 0.13, blue: 0.14, alpha: 1)
let amber = CGColor(srgbRed: 1.0, green: 0.745, blue: 0.212, alpha: 1)
let paper = CGColor(srgbRed: 0.93, green: 0.92, blue: 0.90, alpha: 1)

func render(size: Int) -> CGImage? {
    let s = CGFloat(size)
    guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }

    // macOS icon grid: the tile is inset ~10% with a continuous-ish corner.
    let inset = s * 0.1
    let tile = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    context.addPath(CGPath(roundedRect: tile, cornerWidth: tile.width * 0.225, cornerHeight: tile.width * 0.225, transform: nil))
    context.setFillColor(charcoal)
    context.fillPath()

    let unit = tile.width
    let line = max(1, unit * 0.045)

    // The virtual display behind: dashed outline, up and to the right.
    let back = CGRect(x: tile.minX + unit * 0.30, y: tile.minY + unit * 0.40, width: unit * 0.56, height: unit * 0.36)
    context.setStrokeColor(paper)
    context.setLineWidth(line)
    context.setLineDash(phase: 0, lengths: [unit * 0.07, unit * 0.045])
    context.addPath(CGPath(roundedRect: back, cornerWidth: unit * 0.05, cornerHeight: unit * 0.05, transform: nil))
    context.strokePath()
    context.setLineDash(phase: 0, lengths: [])

    // The display in front: solid amber screen with a charcoal gap behind it
    // so it reads as in front.
    let front = CGRect(x: tile.minX + unit * 0.13, y: tile.minY + unit * 0.27, width: unit * 0.58, height: unit * 0.38)
    context.setFillColor(charcoal)
    context.addPath(CGPath(roundedRect: front.insetBy(dx: -line * 1.4, dy: -line * 1.4),
                           cornerWidth: unit * 0.07, cornerHeight: unit * 0.07, transform: nil))
    context.fillPath()
    context.setFillColor(amber)
    context.addPath(CGPath(roundedRect: front, cornerWidth: unit * 0.05, cornerHeight: unit * 0.05, transform: nil))
    context.fillPath()

    // Stand.
    let stemWidth = unit * 0.07
    context.fill(CGRect(x: front.midX - stemWidth / 2, y: front.minY - unit * 0.08, width: stemWidth, height: unit * 0.08))
    let foot = CGRect(x: front.midX - unit * 0.14, y: front.minY - unit * 0.115, width: unit * 0.28, height: unit * 0.05)
    context.addPath(CGPath(roundedRect: foot, cornerWidth: foot.height / 2, cornerHeight: foot.height / 2, transform: nil))
    context.fillPath()

    return context.makeImage()
}

guard CommandLine.arguments.count > 1 else {
    print("usage: make-icon.swift <output.iconset>")
    exit(2)
}
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = base * scale
        guard let image = render(size: pixels) else { continue }
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let url = directory.appendingPathComponent(name)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { continue }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }
}
print("Wrote \(directory.path)")

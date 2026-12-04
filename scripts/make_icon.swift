#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 4 else {
    fputs("Usage: make_icon.swift <input_image> <output_png_1024> <output_icns>\n", stderr)
    exit(1)
}

let inputPath = CommandLine.arguments[1]
let outputPNGPath = CommandLine.arguments[2]
let outputICNSPath = CommandLine.arguments[3]

guard let inputImage = NSImage(contentsOfFile: inputPath),
      let cgSource = inputImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load input image: \(inputPath)\n", stderr)
    exit(1)
}

func renderSquirclePNG(size: Int, source: CGImage) -> Data? {
    let canvasSize = CGFloat(size)
    let scale = canvasSize / 1024.0
    let tileSize = 824.0 * scale
    let inset = (canvasSize - tileSize) / 2.0
    let cornerRadius = 185.0 * scale

    guard let rep = NSBitmapImageRep(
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
    ) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    if let ctx = NSGraphicsContext.current?.cgContext {
        ctx.interpolationQuality = .high
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)

        let tileRect = CGRect(x: inset, y: inset, width: tileSize, height: tileSize)
        let tilePath = CGPath(roundedRect: tileRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

        // 1. macOS Dock drop shadow
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -14.0 * scale),
            blur: 26.0 * scale,
            color: NSColor.black.withAlphaComponent(0.28).cgColor
        )
        ctx.addPath(tilePath)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // 2. Clipped full-bleed artwork inside the macOS squircle
        ctx.saveGState()
        ctx.addPath(tilePath)
        ctx.clip()
        ctx.draw(source, in: tileRect)
        ctx.restoreGState()

        // 3. Crisp specular inner rim highlight
        ctx.saveGState()
        let lineW = max(1.0, 3.0 * scale)
        let borderRect = tileRect.insetBy(dx: lineW / 2.0, dy: lineW / 2.0)
        let borderPath = CGPath(
            roundedRect: borderRect,
            cornerWidth: max(0, cornerRadius - lineW / 2.0),
            cornerHeight: max(0, cornerRadius - lineW / 2.0),
            transform: nil
        )
        ctx.addPath(borderPath)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.24).cgColor)
        ctx.setLineWidth(lineW)
        ctx.strokePath()
        ctx.restoreGState()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var big = value.bigEndian
    withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
}

// Render 1024 PNG
guard let png1024 = renderSquirclePNG(size: 1024, source: cgSource) else {
    fputs("Failed to render 1024 PNG\n", stderr)
    exit(1)
}
try png1024.write(to: URL(fileURLWithPath: outputPNGPath))

// Build standard Apple ICNS container with all standard & Retina PNG chunks
let icnsEntries: [(fourCC: String, pixels: Int)] = [
    ("icp4", 16),   // 16x16
    ("icp5", 32),   // 32x32
    ("ic11", 32),   // 16x16@2x
    ("icp6", 64),   // 64x64
    ("ic12", 64),   // 32x32@2x
    ("ic07", 128),  // 128x128
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),  // 256x256
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),  // 512x512
    ("ic10", 1024)  // 512x512@2x
]

var renderedBySize: [Int: Data] = [1024: png1024]
var body = Data()

for entry in icnsEntries {
    let pngData: Data
    if let existing = renderedBySize[entry.pixels] {
        pngData = existing
    } else if let created = renderSquirclePNG(size: entry.pixels, source: cgSource) {
        renderedBySize[entry.pixels] = created
        pngData = created
    } else {
        fputs("Failed to render \(entry.pixels)px PNG\n", stderr)
        exit(1)
    }

    body.append(entry.fourCC.data(using: .ascii)!)
    appendUInt32BE(&body, UInt32(8 + pngData.count))
    body.append(pngData)
}

var icnsData = Data()
icnsData.append("icns".data(using: .ascii)!)
appendUInt32BE(&icnsData, UInt32(8 + body.count))
icnsData.append(body)

try icnsData.write(to: URL(fileURLWithPath: outputICNSPath))
print("Generated \(outputPNGPath) and \(outputICNSPath) (\(icnsData.count) bytes)")

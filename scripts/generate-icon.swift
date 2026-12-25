#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO

/// Rasterizes an SVG source (default: `Packaging/AppIcon.svg`) into all standard macOS icon sizes
/// (16px to 1024px) and writes a standard Apple `.icns` container.
///
/// Usage:
///   generate-icon.swift [svgPath] [icnsOutputPath] [optional1024PreviewPNGPath]

let arguments = CommandLine.arguments
let svgPath = arguments.count > 1 ? arguments[1] : "Packaging/AppIcon.svg"
let icnsPath = arguments.count > 2 ? arguments[2] : "Packaging/AppIcon.icns"
let svgURL = URL(fileURLWithPath: svgPath)
let icnsURL = URL(fileURLWithPath: icnsPath)

guard FileManager.default.fileExists(atPath: svgURL.path) else {
    fputs("SVG icon source not found at \(svgURL.path)\n", stderr)
    exit(1)
}

guard let svgImage = NSImage(contentsOf: svgURL) else {
    fputs("Failed to load SVG image from \(svgURL.path)\n", stderr)
    exit(1)
}

func rasterizeSVG(_ image: NSImage, pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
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
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }
    NSGraphicsContext.current = nsCtx
    nsCtx.imageInterpolation = .high

    let targetRect = NSRect(x: 0, y: 0, width: size, height: size)
    NSColor.clear.setFill()
    targetRect.fill()

    image.draw(
        in: targetRect,
        from: .zero,
        operation: .sourceOver,
        fraction: 1.0,
        respectFlipped: false,
        hints: [.interpolation: NSNumber(value: NSImageInterpolation.high.rawValue)]
    )

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

func appendUInt32BigEndian(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

// Standard Apple ICNS PNG chunk types covering 16x16@1x through 512x512@2x (1024px).
let icnsEntries: [(osType: String, pixels: Int)] = [
    ("icp4", 16),   // 16x16@1x
    ("ic11", 32),   // 16x16@2x
    ("icp5", 32),   // 32x32@1x
    ("ic12", 64),   // 32x32@2x
    ("ic07", 128),  // 128x128@1x
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),  // 256x256@1x
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),  // 512x512@1x
    ("ic10", 1024), // 512x512@2x
]

var pngCache: [Int: Data] = [:]
var body = Data()

for entry in icnsEntries {
    let pngData: Data
    if let cached = pngCache[entry.pixels] {
        pngData = cached
    } else {
        guard let rendered = rasterizeSVG(svgImage, pixelSize: entry.pixels) else {
            fputs("Failed to rasterize SVG at \(entry.pixels)px\n", stderr)
            exit(1)
        }
        pngCache[entry.pixels] = rendered
        pngData = rendered
    }

    body.append(contentsOf: entry.osType.utf8)
    appendUInt32BigEndian(UInt32(8 + pngData.count), to: &body)
    body.append(pngData)
}

var icnsData = Data()
icnsData.append(contentsOf: "icns".utf8)
appendUInt32BigEndian(UInt32(8 + body.count), to: &icnsData)
icnsData.append(body)

try FileManager.default.createDirectory(
    at: icnsURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try icnsData.write(to: icnsURL)

// Validate that ImageIO decodes every embedded icon representation cleanly.
guard let source = CGImageSourceCreateWithURL(icnsURL as CFURL, nil) else {
    fputs("CGImageSource failed to open \(icnsURL.path)\n", stderr)
    exit(1)
}
let repCount = CGImageSourceGetCount(source)
guard repCount == icnsEntries.count else {
    fputs("Expected \(icnsEntries.count) representations in ICNS, found \(repCount)\n", stderr)
    exit(1)
}

if let previewPath = arguments.count > 3 ? arguments[3] : nil,
   let previewData = pngCache[1024] {
    try previewData.write(to: URL(fileURLWithPath: previewPath))
}

print("Generated \(icnsURL.path) from \(svgURL.lastPathComponent) (\(icnsData.count) bytes, \(repCount) representations)")

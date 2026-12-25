import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Crops captured display images and writes maximum-compatibility image payloads to NSPasteboard.
public enum ImageClipboard {
    /// Crops `displayImage` using an AppKit view-local rectangle inside `displaySize`.
    public static func crop(
        displayImage: CGImage,
        localRect: CGRect,
        displaySize: CGSize
    ) -> CGImage? {
        guard let pixelRect = CoordinateConverter.viewLocalRectToPixelCropRect(
            localRect: localRect,
            viewSize: displaySize,
            imagePixelWidth: displayImage.width,
            imagePixelHeight: displayImage.height
        ) else {
            return nil
        }
        return displayImage.cropping(to: pixelRect)
    }

    /// Encodes a `CGImage` as PNG bytes with DPI metadata matching `scaleFactor` (72 * scaleFactor).
    public static func encodePNG(cgImage: CGImage, scaleFactor: CGFloat) -> Data? {
        let effectiveScale = max(1.0, scaleFactor)
        let dpi = 72.0 * Double(effectiveScale)

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        let properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ]
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return data as Data
    }

    /// Encodes a `CGImage` as TIFF bytes with Retina point size preserved.
    public static func encodeTIFF(cgImage: CGImage, scaleFactor: CGFloat) -> Data? {
        let effectiveScale = max(1.0, scaleFactor)
        let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
        bitmapRep.size = NSSize(
            width: CGFloat(cgImage.width) / effectiveScale,
            height: CGFloat(cgImage.height) / effectiveScale
        )
        return bitmapRep.representation(using: .tiff, properties: [:])
    }

    /// Builds an `NSPasteboardItem` carrying both PNG (`public.png`, preferred) and TIFF
    /// (`public.tiff`) representations with Retina DPI metadata.
    public static func makePasteboardItem(
        cgImage: CGImage,
        scaleFactor: CGFloat
    ) -> NSPasteboardItem? {
        let item = NSPasteboardItem()
        var wroteAny = false

        if let pngData = encodePNG(cgImage: cgImage, scaleFactor: scaleFactor) {
            item.setData(pngData, forType: .png)
            wroteAny = true
        }
        if let tiffData = encodeTIFF(cgImage: cgImage, scaleFactor: scaleFactor) {
            item.setData(tiffData, forType: .tiff)
            wroteAny = true
        }

        return wroteAny ? item : nil
    }

    /// Writes `cgImage` to `pasteboard` with both PNG (`public.png`) and TIFF (`public.tiff`)
    /// representations so Cmd+V works reliably across native AppKit apps, web browsers,
    /// Electron apps, WeChat, Slack, Notes, Messages, and editors.
    @discardableResult
    public static func writeToPasteboard(
        cgImage: CGImage,
        scaleFactor: CGFloat,
        pasteboard: NSPasteboard = .general
    ) -> Bool {
        guard let item = makePasteboardItem(cgImage: cgImage, scaleFactor: scaleFactor) else {
            return false
        }

        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }
}

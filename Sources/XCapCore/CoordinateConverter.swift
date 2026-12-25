import CoreGraphics
import Foundation

/// Converts between macOS Quartz/CoreGraphics global coordinates (top-left origin on primary display),
/// AppKit/Cocoa global coordinates (bottom-left origin on primary display), view-local coordinates,
/// and CGImage pixel coordinates.
public enum CoordinateConverter {
    /// Converts a rectangle from Quartz global coordinates (top-left origin, Y downward)
    /// to AppKit global coordinates (bottom-left origin, Y upward).
    ///
    /// Works identically across multi-display layouts, including displays positioned
    /// above, below, left, or right of the primary display.
    public static func quartzToAppKit(rect: CGRect, primaryDisplayHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryDisplayHeight - (rect.origin.y + rect.size.height),
            width: rect.size.width,
            height: rect.size.height
        )
    }

    /// Converts a point from Quartz global coordinates to AppKit global coordinates.
    public static func quartzToAppKit(point: CGPoint, primaryDisplayHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: primaryDisplayHeight - point.y)
    }

    /// Converts a rectangle from AppKit global coordinates to view-local coordinates
    /// for a display whose AppKit global frame is `displayFrame`.
    public static func appKitGlobalToDisplayLocal(rect: CGRect, displayFrame: CGRect) -> CGRect {
        CGRect(
            x: rect.origin.x - displayFrame.origin.x,
            y: rect.origin.y - displayFrame.origin.y,
            width: rect.size.width,
            height: rect.size.height
        )
    }

    /// Converts a point from view-local coordinates of `displayFrame` into AppKit global coordinates.
    public static func displayLocalToAppKitGlobal(point: CGPoint, displayFrame: CGRect) -> CGPoint {
        CGPoint(
            x: displayFrame.origin.x + point.x,
            y: displayFrame.origin.y + point.y
        )
    }

    /// Converts a view-local rectangle (AppKit bottom-left origin, in points) within `viewSize`
    /// into a clamped pixel rectangle (top-left origin, in pixels) suitable for `CGImage.cropping(to:)`.
    public static func viewLocalRectToPixelCropRect(
        localRect: CGRect,
        viewSize: CGSize,
        imagePixelWidth: Int,
        imagePixelHeight: Int
    ) -> CGRect? {
        guard viewSize.width > 0, viewSize.height > 0,
              imagePixelWidth > 0, imagePixelHeight > 0 else {
            return nil
        }

        let clampedLocal = localRect.standardized.intersection(CGRect(origin: .zero, size: viewSize))
        guard !clampedLocal.isNull, clampedLocal.width > 0, clampedLocal.height > 0 else {
            return nil
        }

        let scaleX = CGFloat(imagePixelWidth) / viewSize.width
        let scaleY = CGFloat(imagePixelHeight) / viewSize.height

        let minX = max(0, min(CGFloat(imagePixelWidth), (clampedLocal.minX * scaleX).rounded()))
        let maxX = max(0, min(CGFloat(imagePixelWidth), (clampedLocal.maxX * scaleX).rounded()))

        // AppKit local Y increases upward; CGImage pixel Y increases downward.
        let topY = max(0, min(CGFloat(imagePixelHeight), ((viewSize.height - clampedLocal.maxY) * scaleY).rounded()))
        let bottomY = max(0, min(CGFloat(imagePixelHeight), ((viewSize.height - clampedLocal.minY) * scaleY).rounded()))

        let width = maxX - minX
        let height = bottomY - topY
        guard width >= 1, height >= 1 else {
            return nil
        }

        return CGRect(x: minX, y: topY, width: width, height: height)
    }

    /// Normalizes a rectangle defined by two drag points and clamps it inside `bounds`.
    public static func normalizedRect(from start: CGPoint, to end: CGPoint, clampedTo bounds: CGRect) -> CGRect {
        let raw = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        let intersected = raw.intersection(bounds)
        return intersected.isNull ? .zero : intersected
    }
}

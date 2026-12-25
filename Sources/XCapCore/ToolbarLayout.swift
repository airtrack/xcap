import CoreGraphics
import Foundation

/// Computes positions for the floating preview action toolbar (`[✕] [✅]`) and dimension badge
/// in display-local AppKit coordinates (bottom-left origin).
public enum ToolbarLayout {
    /// Places the preview action toolbar at the bottom-right of `selectionRect`:
    /// - Prefers placing it immediately below `selectionRect`, right-aligned with `selectionRect.maxX`.
    /// - If there is not enough vertical room below `selectionRect` (for example in full-screen
    ///   capture or when a window touches the bottom of the screen), tucks it neatly inside the
    ///   bottom-right corner of `selectionRect`.
    /// - Always clamps the resulting frame inside `displayBounds` inset by `edgePadding`.
    public static func actionBarFrame(
        for selectionRect: CGRect,
        barSize: CGSize,
        in displayBounds: CGRect,
        gap: CGFloat = 8,
        insideInset: CGFloat = 12,
        edgePadding: CGFloat = 8
    ) -> CGRect {
        let preferredOutsideY = selectionRect.minY - gap - barSize.height
        let minAllowedY = displayBounds.minY + edgePadding
        let maxAllowedY = max(minAllowedY, displayBounds.maxY - edgePadding - barSize.height)

        let rawX: CGFloat
        let rawY: CGFloat

        if preferredOutsideY >= minAllowedY {
            // Room below the selection: sit outside bottom-right.
            rawX = selectionRect.maxX - barSize.width
            rawY = preferredOutsideY
        } else {
            // Near bottom edge or full screen: tuck inside bottom-right of selection.
            rawX = selectionRect.maxX - barSize.width - insideInset
            rawY = selectionRect.minY + insideInset
        }

        let minAllowedX = displayBounds.minX + edgePadding
        let maxAllowedX = max(minAllowedX, displayBounds.maxX - edgePadding - barSize.width)

        let clampedX = min(max(rawX, minAllowedX), maxAllowedX)
        let clampedY = min(max(rawY, minAllowedY), maxAllowedY)

        return CGRect(x: clampedX.rounded(), y: clampedY.rounded(), width: barSize.width, height: barSize.height)
    }

    /// Places the compact size badge near the top-left of `selectionRect`, tucking inside when
    /// `selectionRect` touches the top of the display, and always clamped inside `displayBounds`.
    public static func sizeBadgeFrame(
        for selectionRect: CGRect,
        badgeSize: CGSize,
        in displayBounds: CGRect,
        gap: CGFloat = 8,
        insideInset: CGFloat = 12,
        edgePadding: CGFloat = 8
    ) -> CGRect {
        let preferredAboveY = selectionRect.maxY + gap
        let minAllowedY = displayBounds.minY + edgePadding
        let maxAllowedY = max(minAllowedY, displayBounds.maxY - edgePadding - badgeSize.height)

        let rawX: CGFloat
        let rawY: CGFloat

        if preferredAboveY <= maxAllowedY {
            rawX = selectionRect.minX
            rawY = preferredAboveY
        } else {
            rawX = selectionRect.minX + insideInset
            rawY = selectionRect.maxY - badgeSize.height - insideInset
        }

        let minAllowedX = displayBounds.minX + edgePadding
        let maxAllowedX = max(minAllowedX, displayBounds.maxX - edgePadding - badgeSize.width)

        let clampedX = min(max(rawX, minAllowedX), maxAllowedX)
        let clampedY = min(max(rawY, minAllowedY), maxAllowedY)

        return CGRect(x: clampedX.rounded(), y: clampedY.rounded(), width: badgeSize.width, height: badgeSize.height)
    }
}

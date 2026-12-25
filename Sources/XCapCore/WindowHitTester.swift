import CoreGraphics
import Foundation

/// Represents a snapshot of an on-screen window in AppKit global coordinates.
public struct CapturableWindowInfo: Equatable, Sendable {
    public let windowID: CGWindowID
    public let ownerPID: pid_t
    public let ownerName: String
    public let bundleIdentifier: String?
    public let title: String
    public let layer: Int
    public let alpha: Double
    /// Frame in AppKit global coordinates (bottom-left origin on primary display).
    public let appKitFrame: CGRect

    public init(
        windowID: CGWindowID,
        ownerPID: pid_t,
        ownerName: String,
        bundleIdentifier: String?,
        title: String,
        layer: Int,
        alpha: Double,
        appKitFrame: CGRect
    ) {
        self.windowID = windowID
        self.ownerPID = ownerPID
        self.ownerName = ownerName
        self.bundleIdentifier = bundleIdentifier
        self.title = title
        self.layer = layer
        self.alpha = alpha
        self.appKitFrame = appKitFrame
    }
}

/// Filters macOS window lists and performs front-to-back hover hit-testing.
public enum WindowHitTester {
    /// Window layer of Dock (`kCGDockWindowLevel == 20`). Anything at or above Dock is
    /// system UI chrome (Dock overlay, menu bar, status bar, IME overlays) rather than a normal window.
    public static let maxCapturableLayerExclusive: Int = 20
    public static let minCapturableLayerInclusive: Int = 0
    public static let minWindowEdgeLength: CGFloat = 12.0

    /// Locale-independent system bundle identifiers whose full-screen / background helper windows
    /// should not hijack window hover detection.
    public static let excludedBundleIdentifiers: Set<String> = [
        "com.apple.dock",
        "com.apple.WindowManager",
        "com.apple.wallpaper.agent",
        "com.apple.loginwindow",
        "com.apple.screencaptureui",
        "com.apple.controlcenter",
        "com.apple.systemuiserver",
    ]

    public static let excludedOwnerNames: Set<String> = [
        "Window Server",
        "WindowServer",
    ]

    /// Returns whether a window should be considered hoverable/capturable as an application window.
    public static func isCapturable(_ window: CapturableWindowInfo, excludingPID: pid_t) -> Bool {
        if window.ownerPID == excludingPID || window.ownerPID <= 0 {
            return false
        }
        if window.alpha <= 0.01 {
            return false
        }
        if window.layer < minCapturableLayerInclusive || window.layer >= maxCapturableLayerExclusive {
            return false
        }
        if window.appKitFrame.width < minWindowEdgeLength || window.appKitFrame.height < minWindowEdgeLength {
            return false
        }
        if let bundleID = window.bundleIdentifier, excludedBundleIdentifiers.contains(bundleID) {
            return false
        }
        if excludedOwnerNames.contains(window.ownerName) {
            return false
        }
        return true
    }

    /// Returns the frontmost capturable window containing `globalPoint`, along with its frame
    /// clipped to `displayFrame` (in AppKit global coordinates).
    ///
    /// - Parameter orderedWindows: Windows ordered front-to-back (as returned by `CGWindowListCopyWindowInfo`).
    public static func hitTest(
        globalPoint: CGPoint,
        displayFrame: CGRect,
        orderedWindows: [CapturableWindowInfo],
        excludingPID: pid_t
    ) -> (window: CapturableWindowInfo, clippedAppKitFrame: CGRect)? {
        for window in orderedWindows {
            guard isCapturable(window, excludingPID: excludingPID) else {
                continue
            }
            let clipped = window.appKitFrame.intersection(displayFrame)
            guard !clipped.isNull,
                  clipped.width >= minWindowEdgeLength,
                  clipped.height >= minWindowEdgeLength else {
                continue
            }
            if clipped.contains(globalPoint) {
                return (window, clipped)
            }
        }
        return nil
    }
}

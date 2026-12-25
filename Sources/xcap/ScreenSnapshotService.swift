import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit
import XCapCore

/// Frozen display image and layout metadata captured right before showing the overlay.
struct DisplaySnapshot: Sendable {
    let displayID: CGDirectDisplayID
    /// Display frame in AppKit global coordinates (bottom-left origin on primary display).
    let appKitFrame: CGRect
    /// Backing scale factor (e.g. 2.0 on Retina displays).
    let scaleFactor: CGFloat
    /// Full-resolution frozen image of this display (with cursor hidden).
    let image: CGImage
}

/// Complete frozen desktop state across all displays plus z-ordered windows.
struct DesktopSnapshot: Sendable {
    let displays: [DisplaySnapshot]
    let orderedWindows: [CapturableWindowInfo]
    let ownPID: pid_t
}

enum CaptureSnapshotError: Error {
    case permissionDenied
    case noDisplaysAvailable
    case captureFailed(Error)
}

/// Captures full-resolution display snapshots via ScreenCaptureKit and z-ordered window geometry
/// via CoreGraphics before overlays are shown.
enum ScreenSnapshotService {
    @MainActor
    private struct ScreenDescriptor: Sendable {
        let displayID: CGDirectDisplayID
        let appKitFrame: CGRect
        let scaleFactor: CGFloat
    }

    @MainActor
    static func captureDesktop() async throws -> DesktopSnapshot {
        let screens = NSScreen.screens
        let descriptors: [ScreenDescriptor] = screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
                return nil
            }
            return ScreenDescriptor(
                displayID: id,
                appKitFrame: screen.frame,
                scaleFactor: max(1.0, screen.backingScaleFactor)
            )
        }

        guard !descriptors.isEmpty else {
            throw CaptureSnapshotError.noDisplaysAvailable
        }

        // Snapshot window z-order immediately before any overlay appears.
        let orderedWindows = snapshotOrderedWindows()
        let ownPID = ProcessInfo.processInfo.processIdentifier

        let capturedDisplays = try await captureDisplays(descriptors: descriptors)

        return DesktopSnapshot(
            displays: capturedDisplays,
            orderedWindows: orderedWindows,
            ownPID: ownPID
        )
    }

    private static func captureDisplays(descriptors: [ScreenDescriptor]) async throws -> [DisplaySnapshot] {
        // Obtain shareable content via ScreenCaptureKit off the main actor.
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if !CGPreflightScreenCaptureAccess() || isPermissionError(error) {
                throw CaptureSnapshotError.permissionDenied
            }
            throw CaptureSnapshotError.captureFailed(error)
        }

        let scDisplaysByID = Dictionary(uniqueKeysWithValues: content.displays.map { ($0.displayID, $0) })

        var capturedDisplays: [DisplaySnapshot] = []
        capturedDisplays.reserveCapacity(descriptors.count)

        for descriptor in descriptors {
            guard let scDisplay = scDisplaysByID[descriptor.displayID] else {
                continue
            }
            let image = try await captureSingleDisplay(scDisplay: scDisplay, descriptor: descriptor)
            capturedDisplays.append(
                DisplaySnapshot(
                    displayID: descriptor.displayID,
                    appKitFrame: descriptor.appKitFrame,
                    scaleFactor: descriptor.scaleFactor,
                    image: image
                )
            )
        }

        guard !capturedDisplays.isEmpty else {
            throw CaptureSnapshotError.noDisplaysAvailable
        }

        return capturedDisplays
    }

    private static func captureSingleDisplay(
        scDisplay: SCDisplay,
        descriptor: ScreenDescriptor
    ) async throws -> CGImage {
        let filter = SCContentFilter(display: scDisplay, excludingWindows: [])
        let info = SCShareableContent.info(for: filter)

        let logicalWidth = info.contentRect.width > 0 ? info.contentRect.width : descriptor.appKitFrame.width
        let logicalHeight = info.contentRect.height > 0 ? info.contentRect.height : descriptor.appKitFrame.height
        let effectiveScale = info.pointPixelScale > 0 ? CGFloat(info.pointPixelScale) : descriptor.scaleFactor

        let config = SCStreamConfiguration()
        config.width = max(1, Int((logicalWidth * effectiveScale).rounded()))
        config.height = max(1, Int((logicalHeight * effectiveScale).rounded()))
        config.showsCursor = false
        config.capturesAudio = false
        config.scalesToFit = true
        config.captureResolution = .best
        config.pixelFormat = kCVPixelFormatType_32BGRA

        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            if !CGPreflightScreenCaptureAccess() || isPermissionError(error) {
                throw CaptureSnapshotError.permissionDenied
            }
            throw CaptureSnapshotError.captureFailed(error)
        }
    }

    @MainActor
    private static func snapshotOrderedWindows() -> [CapturableWindowInfo] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let rawList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        var bundleIDCache: [pid_t: String?] = [:]
        var result: [CapturableWindowInfo] = []
        result.reserveCapacity(rawList.count)

        for dict in rawList {
            guard let windowNumber = dict[kCGWindowNumber as String] as? UInt32,
                  let ownerPID = dict[kCGWindowOwnerPID as String] as? pid_t,
                  let boundsDict = dict[kCGWindowBounds as String] as? NSDictionary,
                  let quartzBounds = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }

            let ownerName = dict[kCGWindowOwnerName as String] as? String ?? ""
            let title = dict[kCGWindowName as String] as? String ?? ""
            let layer = dict[kCGWindowLayer as String] as? Int ?? 0
            let alpha = dict[kCGWindowAlpha as String] as? Double ?? 1.0

            let bundleID: String?
            if let cached = bundleIDCache[ownerPID] {
                bundleID = cached
            } else {
                let resolved = NSRunningApplication(processIdentifier: ownerPID)?.bundleIdentifier
                bundleIDCache[ownerPID] = resolved
                bundleID = resolved
            }

            let appKitFrame = CoordinateConverter.quartzToAppKit(
                rect: quartzBounds,
                primaryDisplayHeight: primaryHeight
            )

            result.append(
                CapturableWindowInfo(
                    windowID: CGWindowID(windowNumber),
                    ownerPID: ownerPID,
                    ownerName: ownerName,
                    bundleIdentifier: bundleID,
                    title: title,
                    layer: layer,
                    alpha: alpha,
                    appKitFrame: appKitFrame
                )
            )
        }

        return result
    }

    private static func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        // SCStreamError.userDeclined == -3801
        if nsError.domain == SCStreamErrorDomain && nsError.code == SCStreamError.userDeclined.rawValue {
            return true
        }
        return false
    }

    @MainActor
    static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

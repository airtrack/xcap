import CoreGraphics
import Foundation

/// Kind of capture target being hovered or previewed.
public enum CaptureKind: Equatable, Sendable {
    case window(windowID: CGWindowID, title: String, ownerName: String)
    case fullScreen
    case region
}

/// Active hover target on a specific display (all rects in display-local AppKit coordinates).
public struct HoverTarget: Equatable, Sendable {
    public let displayID: CGDirectDisplayID
    public let localRect: CGRect
    public let kind: CaptureKind

    public init(displayID: CGDirectDisplayID, localRect: CGRect, kind: CaptureKind) {
        self.displayID = displayID
        self.localRect = localRect
        self.kind = kind
    }
}

/// Complete state of a screenshot session.
public enum CapturePhase: Equatable, Sendable {
    /// Moving mouse freely: highlights hovered window, or full display if over empty desktop.
    case hovering(HoverTarget?)
    /// Left mouse button pressed, waiting to distinguish a click from a drag.
    case mouseDownPending(displayID: CGDirectDisplayID, anchor: CGPoint, fallbackTarget: HoverTarget)
    /// Left mouse button dragged past threshold: drawing a custom region rectangle.
    case dragging(displayID: CGDirectDisplayID, anchor: CGPoint, current: CGPoint, localRect: CGRect)
    /// Capture region finalized; displayed in-place with discard (✕) and confirm (✅) buttons.
    case previewing(displayID: CGDirectDisplayID, localRect: CGRect, kind: CaptureKind)
}

/// Pure, testable state machine driving xcap's three capture modes and in-place preview.
public struct CaptureStateMachine: Sendable {
    /// Minimum mouse movement in points required to transition a click into a region drag.
    public static let dragThreshold: CGFloat = 4.0
    /// Minimum width and height in points required for a dragged region to enter preview.
    public static let minRegionSize: CGFloat = 2.0

    public private(set) var phase: CapturePhase = .hovering(nil)

    public init(initialPhase: CapturePhase = .hovering(nil)) {
        self.phase = initialPhase
    }

    /// Updates hover target as the pointer moves across a display.
    /// Ignored while dragging or already in preview mode.
    public mutating func handleMouseMoved(target: HoverTarget) {
        switch phase {
        case .hovering:
            phase = .hovering(target)
        case .mouseDownPending, .dragging, .previewing:
            break
        }
    }

    /// Records a left mouse press at `localPoint` on `displayID`.
    public mutating func handleMouseDown(
        displayID: CGDirectDisplayID,
        localPoint: CGPoint,
        fallbackTarget: HoverTarget
    ) {
        guard case .hovering = phase else {
            return
        }
        phase = .mouseDownPending(displayID: displayID, anchor: localPoint, fallbackTarget: fallbackTarget)
    }

    /// Updates drag rectangle as the user moves with the left mouse button held down.
    public mutating func handleMouseDragged(
        displayID: CGDirectDisplayID,
        localPoint: CGPoint,
        displayBounds: CGRect
    ) {
        switch phase {
        case let .mouseDownPending(activeDisplay, anchor, _):
            guard activeDisplay == displayID else { return }
            let distance = hypot(localPoint.x - anchor.x, localPoint.y - anchor.y)
            guard distance >= Self.dragThreshold else { return }
            let rect = CoordinateConverter.normalizedRect(from: anchor, to: localPoint, clampedTo: displayBounds)
            phase = .dragging(displayID: displayID, anchor: anchor, current: localPoint, localRect: rect)

        case let .dragging(activeDisplay, anchor, _, _):
            guard activeDisplay == displayID else { return }
            let rect = CoordinateConverter.normalizedRect(from: anchor, to: localPoint, clampedTo: displayBounds)
            phase = .dragging(displayID: displayID, anchor: anchor, current: localPoint, localRect: rect)

        case .hovering, .previewing:
            break
        }
    }

    /// Completes either a click capture (window / full screen) or a dragged region capture,
    /// transitioning into `.previewing`.
    public mutating func handleMouseUp(
        displayID: CGDirectDisplayID,
        localPoint: CGPoint,
        displayBounds: CGRect
    ) {
        switch phase {
        case let .mouseDownPending(activeDisplay, _, fallbackTarget):
            guard activeDisplay == displayID else { return }
            let clamped = fallbackTarget.localRect.intersection(displayBounds)
            guard !clamped.isNull, clamped.width >= 1, clamped.height >= 1 else {
                phase = .hovering(fallbackTarget)
                return
            }
            phase = .previewing(displayID: displayID, localRect: clamped, kind: fallbackTarget.kind)

        case let .dragging(activeDisplay, anchor, _, _):
            guard activeDisplay == displayID else { return }
            let finalRect = CoordinateConverter.normalizedRect(from: anchor, to: localPoint, clampedTo: displayBounds)
            if finalRect.width >= Self.minRegionSize && finalRect.height >= Self.minRegionSize {
                phase = .previewing(displayID: displayID, localRect: finalRect, kind: .region)
            } else {
                phase = .hovering(nil)
            }

        case .hovering, .previewing:
            break
        }
    }

    /// Returns whether a right-click should immediately cancel and exit capture mode.
    /// Enabled during all selection states (`.hovering`, `.mouseDownPending`, `.dragging`).
    public var shouldCancelOnRightClick: Bool {
        switch phase {
        case .hovering, .mouseDownPending, .dragging:
            return true
        case .previewing:
            return false
        }
    }
}

import AppKit

/// Full-screen borderless non-activating panel sitting above Menu Bar, Dock, and full-screen spaces.
/// Using `.nonactivatingPanel` avoids stealing app focus, preventing Space switches, menu bar
/// flicker, and active-window jumps when entering or exiting capture mode.
@MainActor
final class CaptureOverlayWindow: NSPanel {
    var onCancelRequested: (() -> Void)?

    init(frame: CGRect, contentView: NSView) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.contentView = contentView
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true
        worksWhenModal = true
        isOpaque = true
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
        isReleasedWhenClosed = false
        // Keep level assignment last and never set `isFloatingPanel = true`, which resets level to 3 (below Menu Bar & Dock).
        level = .screenSaver
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Prevent AppKit from pushing the full-screen overlay below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func cancelOperation(_ sender: Any?) {
        onCancelRequested?()
    }
}

import AppKit
import CoreGraphics
import OSLog
import QuartzCore
import XCapCore

private let sessionLogger = Logger(subsystem: "com.xcap.app", category: "CaptureSession")

/// Coordinates a complete multi-display screenshot session from global hotkey activation
/// through window/full-screen/region selection, in-place preview, and clipboard export.
@MainActor
final class CaptureSessionController: CaptureOverlayViewDelegate {
    private let hotKeyManager: GlobalHotKeyManager
    private var isCapturing = false
    private var isStarting = false
    private var snapshot: DesktopSnapshot?
    private var stateMachine = CaptureStateMachine()
    private var overlayWindows: [CGDirectDisplayID: CaptureOverlayWindow] = [:]
    private var overlayViews: [CGDirectDisplayID: CaptureOverlayView] = [:]
    private var localKeyMonitor: Any?

    init(hotKeyManager: GlobalHotKeyManager) {
        self.hotKeyManager = hotKeyManager
        self.hotKeyManager.onCancelSession = { [weak self] in
            self?.finishSession()
        }
        self.hotKeyManager.onConfirmPreview = { [weak self] in
            self?.confirmPreviewCapture()
        }
    }

    func beginCaptureSession() {
        guard !isCapturing && !isStarting else {
            return
        }
        isStarting = true

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isStarting = false }

            do {
                let captured = try await ScreenSnapshotService.captureDesktop()
                self.presentOverlays(for: captured)
            } catch CaptureSnapshotError.permissionDenied {
                sessionLogger.warning("Screen recording permission is required to capture.")
                self.presentPermissionAlert()
            } catch {
                sessionLogger.error("Screen capture failed: \(String(describing: error))")
            }
        }
    }

    func cancelIfActive() {
        guard isCapturing else { return }
        finishSession()
    }

    // MARK: - Presentation (Zero-Flicker Non-Activating Reveal)

    private func presentOverlays(for desktopSnapshot: DesktopSnapshot) {
        snapshot = desktopSnapshot
        stateMachine = CaptureStateMachine()
        isCapturing = true

        // 1. Resolve initial hover state BEFORE creating or revealing any window so Frame 0
        //    already displays the exact highlight with zero black/dim flash.
        let initialMouseGlobal = NSEvent.mouseLocation
        if let initialDisplay = desktopSnapshot.displays.first(where: { $0.appKitFrame.contains(initialMouseGlobal) }) {
            let localPoint = CGPoint(
                x: initialMouseGlobal.x - initialDisplay.appKitFrame.origin.x,
                y: initialMouseGlobal.y - initialDisplay.appKitFrame.origin.y
            )
            if let initialTarget = computeHoverTarget(localPoint: localPoint, on: initialDisplay.displayID) {
                stateMachine.handleMouseMoved(target: initialTarget)
            }
        }

        // 2. Build and pre-render all non-activating panels with animations disabled.
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let screensByID: [CGDirectDisplayID: NSScreen] = Dictionary(
            uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
                guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
                    return nil
                }
                return (id, screen)
            }
        )

        for display in desktopSnapshot.displays {
            let view = CaptureOverlayView(snapshot: display)
            view.delegate = self
            view.apply(phase: stateMachine.phase)

            let panel = CaptureOverlayWindow(frame: display.appKitFrame, contentView: view)
            if let screenColorSpace = screensByID[display.displayID]?.colorSpace {
                panel.colorSpace = screenColorSpace
            }
            panel.setFrame(display.appKitFrame, display: false)
            panel.onCancelRequested = { [weak self] in
                self?.finishSession()
            }
            panel.displayIfNeeded()

            overlayViews[display.displayID] = view
            overlayWindows[display.displayID] = panel
        }

        // 3. Order panels front without activating NSApp (zero Space/MenuBar/window jump).
        for panel in overlayWindows.values {
            panel.orderFrontRegardless()
        }
        CATransaction.commit()

        // 4. Register temporary Carbon ESC hotkey (works globally with zero Accessibility permissions).
        hotKeyManager.registerEscapeHotKey()
        installLocalKeyMonitor()
        NSCursor.crosshair.set()
    }

    private func finishSession() {
        guard isCapturing || !overlayWindows.isEmpty else { return }

        hotKeyManager.unregisterSessionHotKeys()
        removeLocalKeyMonitor()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for panel in overlayWindows.values {
            panel.orderOut(nil)
            panel.close()
        }
        CATransaction.commit()

        overlayWindows.removeAll()
        overlayViews.removeAll()
        snapshot = nil
        stateMachine = CaptureStateMachine()
        isCapturing = false
        NSCursor.arrow.set()
    }

    // MARK: - Local Key Monitor Fallback

    private func installLocalKeyMonitor() {
        removeLocalKeyMonitor()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            switch event.keyCode {
            case 53: // ESC
                self.finishSession()
                return nil
            case 36, 76: // Return / Keypad Enter
                if case .previewing = self.stateMachine.phase {
                    self.confirmPreviewCapture()
                    return nil
                }
                return event
            default:
                return event
            }
        }
    }

    private func removeLocalKeyMonitor() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }

    // MARK: - Hover Resolution

    private func computeHoverTarget(localPoint: CGPoint, on displayID: CGDirectDisplayID) -> HoverTarget? {
        guard let snapshot,
              let display = snapshot.displays.first(where: { $0.displayID == displayID }) else {
            return nil
        }

        let globalPoint = CoordinateConverter.displayLocalToAppKitGlobal(
            point: localPoint,
            displayFrame: display.appKitFrame
        )

        if let hit = WindowHitTester.hitTest(
            globalPoint: globalPoint,
            displayFrame: display.appKitFrame,
            orderedWindows: snapshot.orderedWindows,
            excludingPID: snapshot.ownPID
        ) {
            let localRect = CoordinateConverter.appKitGlobalToDisplayLocal(
                rect: hit.clippedAppKitFrame,
                displayFrame: display.appKitFrame
            )
            return HoverTarget(
                displayID: displayID,
                localRect: localRect,
                kind: .window(
                    windowID: hit.window.windowID,
                    title: hit.window.title,
                    ownerName: hit.window.ownerName
                )
            )
        } else {
            // Cursor is not over any application window -> full-screen pending capture state.
            let fullLocalRect = CGRect(origin: .zero, size: display.appKitFrame.size)
            return HoverTarget(
                displayID: displayID,
                localRect: fullLocalRect,
                kind: .fullScreen
            )
        }
    }

    private func updateHover(at localPoint: CGPoint, on displayID: CGDirectDisplayID) {
        guard let target = computeHoverTarget(localPoint: localPoint, on: displayID) else {
            return
        }
        stateMachine.handleMouseMoved(target: target)
        syncOverlayViews()
    }

    private func syncOverlayViews() {
        let currentPhase = stateMachine.phase
        if case .previewing = currentPhase {
            hotKeyManager.registerConfirmHotKeys()
        }
        for view in overlayViews.values {
            view.apply(phase: currentPhase)
        }
    }

    // MARK: - CaptureOverlayViewDelegate

    func overlayView(_ view: CaptureOverlayView, didMoveTo localPoint: CGPoint, on displayID: CGDirectDisplayID) {
        updateHover(at: localPoint, on: displayID)
    }

    func overlayView(_ view: CaptureOverlayView, didMouseDownAt localPoint: CGPoint, on displayID: CGDirectDisplayID) {
        guard let fallbackTarget = computeHoverTarget(localPoint: localPoint, on: displayID) else {
            return
        }
        stateMachine.handleMouseDown(
            displayID: displayID,
            localPoint: localPoint,
            fallbackTarget: fallbackTarget
        )
        syncOverlayViews()
    }

    func overlayView(_ view: CaptureOverlayView, didDragTo localPoint: CGPoint, on displayID: CGDirectDisplayID) {
        let displayBounds = CGRect(origin: .zero, size: view.displaySnapshot.appKitFrame.size)
        stateMachine.handleMouseDragged(
            displayID: displayID,
            localPoint: localPoint,
            displayBounds: displayBounds
        )
        syncOverlayViews()
    }

    func overlayView(_ view: CaptureOverlayView, didMouseUpAt localPoint: CGPoint, on displayID: CGDirectDisplayID) {
        let displayBounds = CGRect(origin: .zero, size: view.displaySnapshot.appKitFrame.size)
        stateMachine.handleMouseUp(
            displayID: displayID,
            localPoint: localPoint,
            displayBounds: displayBounds
        )
        syncOverlayViews()
    }

    func overlayViewDidRightClick(_ view: CaptureOverlayView) {
        if stateMachine.shouldCancelOnRightClick {
            finishSession()
        }
    }

    func overlayViewDidConfirm(_ view: CaptureOverlayView) {
        confirmPreviewCapture()
    }

    func overlayViewDidCancel(_ view: CaptureOverlayView) {
        finishSession()
    }

    // MARK: - Finalize & Copy to Clipboard

    private func confirmPreviewCapture() {
        guard case let .previewing(displayID, localRect, _) = stateMachine.phase,
              let snapshot,
              let display = snapshot.displays.first(where: { $0.displayID == displayID }) else {
            finishSession()
            return
        }

        if let cropped = ImageClipboard.crop(
            displayImage: display.image,
            localRect: localRect,
            displaySize: display.appKitFrame.size
        ) {
            let copied = ImageClipboard.writeToPasteboard(
                cgImage: cropped,
                scaleFactor: display.scaleFactor,
                pasteboard: .general
            )
            if copied {
                sessionLogger.info("Copied screenshot (\(cropped.width)x\(cropped.height)px) to clipboard")
            } else {
                sessionLogger.error("Failed to write cropped image to NSPasteboard.general")
            }
        } else {
            sessionLogger.error("Failed to crop display image for rect \(String(describing: localRect))")
        }

        finishSession()
    }

    // MARK: - Permission Guidance

    private func presentPermissionAlert() {
        _ = CGRequestScreenCaptureAccess()

        let strings = L10n.current
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = strings.permissionAlertTitle
        alert.informativeText = strings.permissionAlertMessage
        alert.addButton(withTitle: strings.permissionAlertOpenSettings)
        alert.addButton(withTitle: strings.permissionAlertCancel)

        if alert.runModal() == .alertFirstButtonReturn {
            ScreenSnapshotService.openScreenRecordingSettings()
        }
    }
}

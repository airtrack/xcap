import AppKit
import CoreGraphics
import QuartzCore
import XCapCore

@MainActor
protocol CaptureOverlayViewDelegate: AnyObject {
    func overlayView(_ view: CaptureOverlayView, didMoveTo localPoint: CGPoint, on displayID: CGDirectDisplayID)
    func overlayView(_ view: CaptureOverlayView, didMouseDownAt localPoint: CGPoint, on displayID: CGDirectDisplayID)
    func overlayView(_ view: CaptureOverlayView, didDragTo localPoint: CGPoint, on displayID: CGDirectDisplayID)
    func overlayView(_ view: CaptureOverlayView, didMouseUpAt localPoint: CGPoint, on displayID: CGDirectDisplayID)
    func overlayViewDidRightClick(_ view: CaptureOverlayView)
    func overlayViewDidConfirm(_ view: CaptureOverlayView)
    func overlayViewDidCancel(_ view: CaptureOverlayView)
}

/// Full-display interactive canvas layered cleanly into:
/// 1. `BackgroundImageView`: GPU-backed `CALayer` displaying the frozen display `CGImage` at Frame 0
/// 2. `OverlayAnnotationView`: lightweight transparent dim cutout, border, and size badge
/// 3. `PreviewActionToolbar`: floating `[✕] [✅]` bar in preview mode
@MainActor
final class CaptureOverlayView: NSView {
    let displaySnapshot: DisplaySnapshot
    weak var delegate: CaptureOverlayViewDelegate?

    private var phase: CapturePhase = .hovering(nil)
    private var trackingArea: NSTrackingArea?
    private let backgroundView: FrozenDisplayImageView
    private let annotationView: OverlayAnnotationView
    private let toolbar = PreviewActionToolbar(frame: CGRect(origin: .zero, size: PreviewActionToolbar.defaultSize))

    init(snapshot: DisplaySnapshot) {
        self.displaySnapshot = snapshot
        let initialBounds = CGRect(origin: .zero, size: snapshot.appKitFrame.size)
        self.backgroundView = FrozenDisplayImageView(
            frame: initialBounds,
            image: snapshot.image,
            scaleFactor: snapshot.scaleFactor
        )
        self.annotationView = OverlayAnnotationView(
            frame: initialBounds,
            displayID: snapshot.displayID
        )
        super.init(frame: initialBounds)

        wantsLayer = true
        layerContentsRedrawPolicy = .never

        backgroundView.autoresizingMask = [.width, .height]
        addSubview(backgroundView)

        annotationView.autoresizingMask = [.width, .height]
        addSubview(annotationView)

        toolbar.isHidden = true
        toolbar.onDiscard = { [weak self] in
            guard let self else { return }
            self.delegate?.overlayViewDidCancel(self)
        }
        toolbar.onConfirm = { [weak self] in
            guard let self else { return }
            self.delegate?.overlayViewDidConfirm(self)
        }
        addSubview(toolbar)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func apply(phase: CapturePhase) {
        let wasPreviewing = isPreviewingOnThisDisplay(self.phase)
        self.phase = phase
        let nowPreviewing = isPreviewingOnThisDisplay(phase)

        if case let .previewing(activeDisplay, localRect, _) = phase,
           activeDisplay == displaySnapshot.displayID {
            let toolbarFrame = ToolbarLayout.actionBarFrame(
                for: localRect,
                barSize: PreviewActionToolbar.defaultSize,
                in: bounds
            )
            toolbar.frame = toolbarFrame
            toolbar.isHidden = false
        } else {
            toolbar.isHidden = true
        }

        annotationView.update(phase: phase)

        if wasPreviewing != nowPreviewing {
            window?.invalidateCursorRects(for: self)
            applyCurrentCursor()
        }
    }

    private func isPreviewingOnThisDisplay(_ phase: CapturePhase) -> Bool {
        if case let .previewing(activeDisplay, _, _) = phase {
            return activeDisplay == displaySnapshot.displayID
        }
        return false
    }

    private func applyCurrentCursor() {
        switch phase {
        case .previewing:
            NSCursor.arrow.set()
        case .hovering, .mouseDownPending, .dragging:
            NSCursor.crosshair.set()
        }
    }

    // MARK: - Tracking & Cursor

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        switch phase {
        case .previewing:
            addCursorRect(bounds, cursor: .arrow)
        case .hovering, .mouseDownPending, .dragging:
            addCursorRect(bounds, cursor: .crosshair)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        applyCurrentCursor()
    }

    // MARK: - Mouse Events

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        delegate?.overlayView(self, didMoveTo: local, on: displaySnapshot.displayID)
    }

    override func mouseEntered(with event: NSEvent) {
        applyCurrentCursor()
        let local = convert(event.locationInWindow, from: nil)
        delegate?.overlayView(self, didMoveTo: local, on: displaySnapshot.displayID)
    }

    override func mouseDown(with event: NSEvent) {
        if case .previewing = phase {
            return
        }
        let local = convert(event.locationInWindow, from: nil)
        delegate?.overlayView(self, didMouseDownAt: local, on: displaySnapshot.displayID)
    }

    override func mouseDragged(with event: NSEvent) {
        if case .previewing = phase {
            return
        }
        let local = convert(event.locationInWindow, from: nil)
        delegate?.overlayView(self, didDragTo: local, on: displaySnapshot.displayID)
    }

    override func mouseUp(with event: NSEvent) {
        if case .previewing = phase {
            return
        }
        let local = convert(event.locationInWindow, from: nil)
        delegate?.overlayView(self, didMouseUpAt: local, on: displaySnapshot.displayID)
    }

    override func rightMouseDown(with event: NSEvent) {
        delegate?.overlayViewDidRightClick(self)
    }

    // MARK: - Keyboard Events (backup alongside Carbon session hotkeys)

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: // Escape
            delegate?.overlayViewDidCancel(self)
        case 36, 76: // Return / Keypad Enter
            if case .previewing = phase {
                delegate?.overlayViewDidConfirm(self)
            }
        default:
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        delegate?.overlayViewDidCancel(self)
    }
}

/// Hosts the frozen full-resolution `CGImage` directly on its backing `CALayer` with
/// `layerContentsRedrawPolicy = .never` so AppKit never clears or re-uploads it on mouse moves.
@MainActor
private final class FrozenDisplayImageView: NSView {
    private let frozenImage: CGImage
    private let scaleFactor: CGFloat

    init(frame: CGRect, image: CGImage, scaleFactor: CGFloat) {
        self.frozenImage = image
        self.scaleFactor = scaleFactor
        super.init(frame: frame)
        layerContentsRedrawPolicy = .never
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func makeBackingLayer() -> CALayer {
        let layer = CALayer()
        layer.contents = frozenImage
        layer.contentsScale = scaleFactor
        layer.contentsGravity = .resize
        layer.magnificationFilter = .nearest
        layer.minificationFilter = .linear
        layer.isOpaque = true
        layer.actions = [
            "contents": NSNull(),
            "bounds": NSNull(),
            "position": NSNull(),
            "frame": NSNull(),
        ]
        return layer
    }
}

/// Transparent lightweight overlay rendering only the dim mask cutout, selection border, and badge
/// above `FrozenDisplayImageView`.
@MainActor
private final class OverlayAnnotationView: NSView {
    private let displayID: CGDirectDisplayID
    private var phase: CapturePhase = .hovering(nil)

    init(frame: CGRect, displayID: CGDirectDisplayID) {
        self.displayID = displayID
        super.init(frame: frame)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(phase: CapturePhase) {
        self.phase = phase
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        let renderTarget = resolveRenderTarget()

        ctx.saveGState()
        ctx.setFillColor(NSColor.black.withAlphaComponent(renderTarget.dimAlpha).cgColor)
        if let rect = renderTarget.cutoutRect {
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addRect(rect)
            ctx.addPath(path)
            ctx.fillPath(using: .evenOdd)
        } else {
            ctx.fill(bounds)
        }
        ctx.restoreGState()

        if let rect = renderTarget.cutoutRect {
            drawSelectionBorder(
                in: ctx,
                rect: rect,
                isFullScreen: renderTarget.isFullScreen,
                isPreview: renderTarget.isPreview
            )
            if let label = renderTarget.badgeLabel {
                drawBadge(label: label, for: rect)
            }
        }
    }

    private struct RenderTarget {
        let cutoutRect: CGRect?
        let dimAlpha: CGFloat
        let isFullScreen: Bool
        let isPreview: Bool
        let badgeLabel: String?
    }

    private func resolveRenderTarget() -> RenderTarget {
        switch phase {
        case let .hovering(target):
            guard let target, target.displayID == displayID else {
                return RenderTarget(cutoutRect: nil, dimAlpha: 0.36, isFullScreen: false, isPreview: false, badgeLabel: nil)
            }
            return RenderTarget(
                cutoutRect: target.localRect,
                dimAlpha: 0.38,
                isFullScreen: target.kind == .fullScreen,
                isPreview: false,
                badgeLabel: formatBadgeText(for: target.localRect, kind: target.kind)
            )

        case let .mouseDownPending(activeDisplay, _, fallbackTarget):
            guard activeDisplay == displayID else {
                return RenderTarget(cutoutRect: nil, dimAlpha: 0.36, isFullScreen: false, isPreview: false, badgeLabel: nil)
            }
            return RenderTarget(
                cutoutRect: fallbackTarget.localRect,
                dimAlpha: 0.38,
                isFullScreen: fallbackTarget.kind == .fullScreen,
                isPreview: false,
                badgeLabel: formatBadgeText(for: fallbackTarget.localRect, kind: fallbackTarget.kind)
            )

        case let .dragging(activeDisplay, _, _, localRect):
            guard activeDisplay == displayID else {
                return RenderTarget(cutoutRect: nil, dimAlpha: 0.42, isFullScreen: false, isPreview: false, badgeLabel: nil)
            }
            return RenderTarget(
                cutoutRect: localRect,
                dimAlpha: 0.42,
                isFullScreen: false,
                isPreview: false,
                badgeLabel: formatBadgeText(for: localRect, kind: .region)
            )

        case let .previewing(activeDisplay, localRect, kind):
            guard activeDisplay == displayID else {
                return RenderTarget(cutoutRect: nil, dimAlpha: 0.46, isFullScreen: false, isPreview: true, badgeLabel: nil)
            }
            return RenderTarget(
                cutoutRect: localRect,
                dimAlpha: 0.46,
                isFullScreen: kind == .fullScreen,
                isPreview: true,
                badgeLabel: nil
            )
        }
    }

    private func drawSelectionBorder(in ctx: CGContext, rect: CGRect, isFullScreen: Bool, isPreview: Bool) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        let strokeWidth: CGFloat = isFullScreen ? 3.5 : (isPreview ? 2.0 : 2.5)
        let strokeRect = isFullScreen
            ? rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
            : rect.insetBy(dx: 0.5, dy: 0.5)

        let innerHairline = strokeRect.insetBy(dx: 1.5, dy: 1.5)
        if innerHairline.width > 4 && innerHairline.height > 4 {
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.55).cgColor)
            ctx.setLineWidth(1.0)
            ctx.stroke(innerHairline)
        }

        let accentBlue = NSColor(srgbRed: 0.04, green: 0.52, blue: 1.0, alpha: 0.96)
        ctx.setStrokeColor(accentBlue.cgColor)
        ctx.setLineWidth(strokeWidth)
        ctx.stroke(strokeRect)

        if case .dragging = phase, rect.width >= 16, rect.height >= 16 {
            let dotSize: CGFloat = 6
            let corners = [
                CGPoint(x: rect.minX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.minX, y: rect.maxY),
                CGPoint(x: rect.maxX, y: rect.maxY),
            ]
            for corner in corners {
                let dotRect = CGRect(
                    x: corner.x - dotSize / 2,
                    y: corner.y - dotSize / 2,
                    width: dotSize,
                    height: dotSize
                )
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fillEllipse(in: dotRect)
                ctx.setStrokeColor(accentBlue.cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokeEllipse(in: dotRect)
            }
        }
    }

    private func formatBadgeText(for rect: CGRect, kind: CaptureKind) -> String {
        let strings = L10n.current
        let w = max(1, Int(rect.width.rounded()))
        let h = max(1, Int(rect.height.rounded()))
        switch kind {
        case .fullScreen:
            return "\(strings.badgeFullScreen) · \(w) × \(h)"
        case .window(_, _, let ownerName):
            if ownerName.isEmpty {
                return "\(strings.badgeWindow) · \(w) × \(h)"
            }
            return "\(ownerName) · \(w) × \(h)"
        case .region:
            return "\(w) × \(h)"
        }
    }

    private func drawBadge(label: String, for rect: CGRect) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white,
        ]
        let attributed = NSAttributedString(string: label, attributes: attributes)
        let textSize = attributed.size()
        let padH: CGFloat = 10
        let padV: CGFloat = 5
        let badgeSize = CGSize(
            width: ceil(textSize.width) + padH * 2,
            height: ceil(textSize.height) + padV * 2
        )
        let badgeFrame = ToolbarLayout.sizeBadgeFrame(
            for: rect,
            badgeSize: badgeSize,
            in: bounds
        )

        let bgPath = NSBezierPath(roundedRect: badgeFrame, xRadius: 6, yRadius: 6)
        NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 0.78).setFill()
        bgPath.fill()

        NSColor.white.withAlphaComponent(0.16).setStroke()
        bgPath.lineWidth = 0.75
        bgPath.stroke()

        let textOrigin = CGPoint(
            x: badgeFrame.minX + padH,
            y: badgeFrame.minY + (badgeFrame.height - textSize.height) / 2
        )
        attributed.draw(at: textOrigin)
    }
}

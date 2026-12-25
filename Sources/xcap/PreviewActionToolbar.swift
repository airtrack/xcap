import AppKit
import XCapCore

/// Sleek frosted-glass floating action bar displayed at the bottom-right of a captured screenshot:
/// Left button: Discard (`✕`), Right button: Confirm (`✅`).
@MainActor
final class PreviewActionToolbar: NSView {
    static let defaultSize = CGSize(width: 94, height: 40)

    var onDiscard: (() -> Void)?
    var onConfirm: (() -> Void)?

    private let backdropView = NSVisualEffectView()
    private let discardButton = ActionIconButton(kind: .discard)
    private let confirmButton = ActionIconButton(kind: .confirm)
    private let dividerView = NSView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        Self.defaultSize
    }

    private func setupView() {
        // Outer container carries the drop shadow without clipping it.
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.36
        layer?.shadowOffset = CGSize(width: 0, height: -4)
        layer?.shadowRadius = 12

        // Inner visual effect view clips the frosted glass cleanly to a rounded pill.
        backdropView.material = .hudWindow
        backdropView.blendingMode = .withinWindow
        backdropView.state = .active
        backdropView.appearance = NSAppearance(named: .darkAqua)
        backdropView.wantsLayer = true
        backdropView.layer?.cornerRadius = 11
        backdropView.layer?.masksToBounds = true
        backdropView.layer?.borderWidth = 1
        backdropView.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
        addSubview(backdropView)

        let strings = L10n.current
        discardButton.toolTip = strings.discardToolTip
        discardButton.setAccessibilityLabel(strings.discardAccessibilityLabel)
        discardButton.onClick = { [weak self] in
            self?.onDiscard?()
        }

        confirmButton.toolTip = strings.confirmToolTip
        confirmButton.setAccessibilityLabel(strings.confirmAccessibilityLabel)
        confirmButton.onClick = { [weak self] in
            self?.onConfirm?()
        }

        dividerView.wantsLayer = true
        dividerView.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor

        backdropView.addSubview(discardButton)
        backdropView.addSubview(dividerView)
        backdropView.addSubview(confirmButton)
    }

    override func layout() {
        super.layout()

        backdropView.frame = bounds
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: 11, cornerHeight: 11, transform: nil)

        let pad: CGFloat = 5
        let dividerWidth: CGFloat = 1
        let buttonWidth = (bounds.width - pad * 2 - dividerWidth - 4) / 2
        let buttonHeight = bounds.height - pad * 2

        discardButton.frame = CGRect(
            x: pad,
            y: pad,
            width: buttonWidth,
            height: buttonHeight
        )

        dividerView.frame = CGRect(
            x: discardButton.frame.maxX + 2,
            y: 9,
            width: dividerWidth,
            height: bounds.height - 18
        )

        confirmButton.frame = CGRect(
            x: dividerView.frame.maxX + 2,
            y: pad,
            width: buttonWidth,
            height: buttonHeight
        )
    }
}

/// Custom hover-aware button rendering crisp native vector symbols for Discard (`✕`) and Confirm (`✅`).
@MainActor
private final class ActionIconButton: NSView {
    enum Kind {
        case discard
        case confirm
    }

    var onClick: (() -> Void)?

    private let kind: Kind
    private var isHovered = false {
        didSet { updateAppearance() }
    }
    private var isPressed = false {
        didSet { updateAppearance() }
    }
    private var trackingArea: NSTrackingArea?

    init(kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        updateAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.pointingHand.set()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        NSCursor.pointingHand.set()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        isPressed = false
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
    }

    override func mouseUp(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(local)
        isPressed = false
        if inside {
            onClick?()
        }
    }

    private func updateAppearance() {
        switch kind {
        case .discard:
            if isPressed {
                layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.32).cgColor
            } else if isHovered {
                layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.20).cgColor
            } else {
                layer?.backgroundColor = NSColor.clear.cgColor
            }
        case .confirm:
            if isPressed {
                layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.32).cgColor
            } else if isHovered {
                layer?.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.20).cgColor
            } else {
                layer?.backgroundColor = NSColor.clear.cgColor
            }
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        ctx.saveGState()
        defer { ctx.restoreGState() }

        let cx = bounds.midX
        let cy = bounds.midY

        switch kind {
        case .discard:
            // Crisp '✕' symbol
            let radius: CGFloat = 5.8
            let strokeColor: NSColor = isHovered
                ? NSColor(srgbRed: 1.0, green: 0.36, blue: 0.34, alpha: 1.0)
                : NSColor.white.withAlphaComponent(0.92)
            ctx.setStrokeColor(strokeColor.cgColor)
            ctx.setLineWidth(2.2)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: cx - radius, y: cy - radius))
            ctx.addLine(to: CGPoint(x: cx + radius, y: cy + radius))
            ctx.move(to: CGPoint(x: cx - radius, y: cy + radius))
            ctx.addLine(to: CGPoint(x: cx + radius, y: cy - radius))
            ctx.strokePath()

        case .confirm:
            // Crisp green rounded-square badge with white checkmark (native vector ✅)
            let badgeSize: CGFloat = 20
            let badgeRect = CGRect(
                x: cx - badgeSize / 2,
                y: cy - badgeSize / 2,
                width: badgeSize,
                height: badgeSize
            )
            let badgePath = CGPath(roundedRect: badgeRect, cornerWidth: 5.5, cornerHeight: 5.5, transform: nil)
            let fillGreen = isPressed
                ? NSColor(srgbRed: 0.16, green: 0.72, blue: 0.30, alpha: 1.0)
                : NSColor(srgbRed: 0.20, green: 0.80, blue: 0.35, alpha: 1.0)
            ctx.addPath(badgePath)
            ctx.setFillColor(fillGreen.cgColor)
            ctx.fillPath()

            // White checkmark inside the green badge
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(2.25)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.move(to: CGPoint(x: cx - 4.6, y: cy - 0.2))
            ctx.addLine(to: CGPoint(x: cx - 1.3, y: cy - 3.6))
            ctx.addLine(to: CGPoint(x: cx + 5.0, y: cy + 3.8))
            ctx.strokePath()
        }
    }
}

import AppKit
import CoreGraphics
import OSLog
import XCapCore

private let logger = Logger(subsystem: "com.xcap.app", category: "AppDelegate")

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let statusMenu = NSMenu()
    private let hotKeyManager = GlobalHotKeyManager()
    private lazy var captureController = CaptureSessionController(hotKeyManager: hotKeyManager)

    private var permissionMenuItem: NSMenuItem?
    private var hotKeyWarningItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Ensure xcap never appears in the Dock or creates a default window.
        NSApp.setActivationPolicy(.accessory)

        setupStatusBarItem()
        setupGlobalHotKey()
    }

    func applicationWillTerminate(_ notification: Notification) {
        captureController.cancelIfActive()
        hotKeyManager.unregisterAll()
    }

    // MARK: - Status Bar

    private func setupStatusBarItem() {
        let strings = L10n.current
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = Self.makeMenuBarIcon()
            button.imagePosition = .imageOnly
            button.toolTip = strings.statusBarToolTip
            button.setAccessibilityLabel("xcap")
        }

        statusMenu.delegate = self

        let captureItem = NSMenuItem(
            title: strings.menuCaptureScreen,
            action: #selector(startCaptureFromMenu),
            keyEquivalent: "a"
        )
        captureItem.keyEquivalentModifierMask = [.control, .command]
        captureItem.target = self
        statusMenu.addItem(captureItem)

        let permItem = NSMenuItem(
            title: strings.menuOpenScreenRecordingSettings,
            action: #selector(openScreenRecordingSettings),
            keyEquivalent: ""
        )
        permItem.target = self
        permItem.isHidden = CGPreflightScreenCaptureAccess()
        statusMenu.addItem(permItem)
        permissionMenuItem = permItem

        let hkWarning = NSMenuItem(title: strings.menuHotKeyConflictWarning, action: nil, keyEquivalent: "")
        hkWarning.isEnabled = false
        hkWarning.isHidden = true
        statusMenu.addItem(hkWarning)
        hotKeyWarningItem = hkWarning

        statusMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: strings.menuQuit,
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        statusMenu.addItem(quitItem)

        item.menu = statusMenu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        permissionMenuItem?.isHidden = CGPreflightScreenCaptureAccess()
    }

    // MARK: - Global Hotkey (Ctrl+Cmd+A)

    private func setupGlobalHotKey() {
        hotKeyManager.onTriggerCapture = { [weak self] in
            self?.triggerCapture()
        }
        let registered = hotKeyManager.registerControlCommandA()
        if !registered {
            logger.error("Failed to register global hotkey Ctrl+Cmd+A; another app may have claimed it.")
            hotKeyWarningItem?.isHidden = false
        }
    }

    // MARK: - Actions

    @objc private func startCaptureFromMenu() {
        // Delay slightly so the menu bar dropdown finishes closing before we snapshot the screen.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.triggerCapture()
        }
    }

    private func triggerCapture() {
        captureController.beginCaptureSession()
    }

    @objc private func openScreenRecordingSettings() {
        ScreenSnapshotService.openScreenRecordingSettings()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Menu Bar Template Icon

    private static func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()

            let inset: CGFloat = 2.5
            let arm: CGFloat = 4.2
            let minX = rect.minX + inset
            let maxX = rect.maxX - inset
            let minY = rect.minY + inset
            let maxY = rect.maxY - inset

            let brackets = NSBezierPath()
            brackets.lineWidth = 1.65
            brackets.lineCapStyle = .round
            brackets.lineJoinStyle = .round

            // Top-left corner
            brackets.move(to: NSPoint(x: minX, y: maxY - arm))
            brackets.line(to: NSPoint(x: minX, y: maxY))
            brackets.line(to: NSPoint(x: minX + arm, y: maxY))

            // Top-right corner
            brackets.move(to: NSPoint(x: maxX - arm, y: maxY))
            brackets.line(to: NSPoint(x: maxX, y: maxY))
            brackets.line(to: NSPoint(x: maxX, y: maxY - arm))

            // Bottom-right corner
            brackets.move(to: NSPoint(x: maxX, y: minY + arm))
            brackets.line(to: NSPoint(x: maxX, y: minY))
            brackets.line(to: NSPoint(x: maxX - arm, y: minY))

            // Bottom-left corner
            brackets.move(to: NSPoint(x: minX + arm, y: minY))
            brackets.line(to: NSPoint(x: minX, y: minY))
            brackets.line(to: NSPoint(x: minX, y: minY + arm))

            brackets.stroke()

            // Subtle crisp center crosshair 'x' mark
            let cx = rect.midX
            let cy = rect.midY
            let r: CGFloat = 2.3
            let cross = NSBezierPath()
            cross.lineWidth = 1.45
            cross.lineCapStyle = .round
            cross.move(to: NSPoint(x: cx - r, y: cy - r))
            cross.line(to: NSPoint(x: cx + r, y: cy + r))
            cross.move(to: NSPoint(x: cx - r, y: cy + r))
            cross.line(to: NSPoint(x: cx + r, y: cy - r))
            cross.stroke()

            return true
        }
        image.isTemplate = true
        return image
    }
}

import AppKit
import CoreGraphics
import ImageIO
import XCTest
@testable import XCapCore

final class XCapCoreTests: XCTestCase {

    // MARK: - CoordinateConverter Tests

    func testQuartzToAppKitPrimaryAndMultiDisplay() {
        let primaryHeight: CGFloat = 1080

        // Primary display itself: Quartz (0, 0, 1920, 1080) -> AppKit (0, 0, 1920, 1080)
        let primary = CoordinateConverter.quartzToAppKit(
            rect: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            primaryDisplayHeight: primaryHeight
        )
        XCTAssertEqual(primary, CGRect(x: 0, y: 0, width: 1920, height: 1080))

        // Window right below menu bar on primary: Quartz (100, 30, 800, 600)
        // AppKit Y = 1080 - (30 + 600) = 450
        let winPrimary = CoordinateConverter.quartzToAppKit(
            rect: CGRect(x: 100, y: 30, width: 800, height: 600),
            primaryDisplayHeight: primaryHeight
        )
        XCTAssertEqual(winPrimary, CGRect(x: 100, y: 450, width: 800, height: 600))

        // Left portrait display: Quartz (-1080, 0, 1080, 1920) -> AppKit (-1080, -840, 1080, 1920)
        let leftPortrait = CoordinateConverter.quartzToAppKit(
            rect: CGRect(x: -1080, y: 0, width: 1080, height: 1920),
            primaryDisplayHeight: primaryHeight
        )
        XCTAssertEqual(leftPortrait, CGRect(x: -1080, y: -840, width: 1080, height: 1920))

        // Display positioned directly above primary: Quartz (0, -1440, 2560, 1440) -> AppKit (0, 1080, 2560, 1440)
        let aboveDisplay = CoordinateConverter.quartzToAppKit(
            rect: CGRect(x: 0, y: -1440, width: 2560, height: 1440),
            primaryDisplayHeight: primaryHeight
        )
        XCTAssertEqual(aboveDisplay, CGRect(x: 0, y: 1080, width: 2560, height: 1440))
    }

    func testViewLocalToRetinaPixelCropRect() {
        let viewSize = CGSize(width: 1000, height: 500)

        // Top-left quadrant in AppKit local coords (y=250..500) -> CGImage pixel y=0..500
        let topLeft = CoordinateConverter.viewLocalRectToPixelCropRect(
            localRect: CGRect(x: 0, y: 250, width: 500, height: 250),
            viewSize: viewSize,
            imagePixelWidth: 2000,
            imagePixelHeight: 1000
        )
        XCTAssertEqual(topLeft, CGRect(x: 0, y: 0, width: 1000, height: 500))

        // Bottom-right quadrant in AppKit local coords (y=0..250) -> CGImage pixel y=500..1000
        let bottomRight = CoordinateConverter.viewLocalRectToPixelCropRect(
            localRect: CGRect(x: 500, y: 0, width: 500, height: 250),
            viewSize: viewSize,
            imagePixelWidth: 2000,
            imagePixelHeight: 1000
        )
        XCTAssertEqual(bottomRight, CGRect(x: 1000, y: 500, width: 1000, height: 500))

        // Slightly out-of-bounds rect clamps cleanly to full pixel bounds
        let clamped = CoordinateConverter.viewLocalRectToPixelCropRect(
            localRect: CGRect(x: -50, y: -20, width: 1200, height: 600),
            viewSize: viewSize,
            imagePixelWidth: 2000,
            imagePixelHeight: 1000
        )
        XCTAssertEqual(clamped, CGRect(x: 0, y: 0, width: 2000, height: 1000))
    }

    // MARK: - WindowHitTester Tests

    func testWindowHitTestFiltersSystemChromeAndRespectsZOrder() {
        let displayFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let myPID: pid_t = 999

        let windows: [CapturableWindowInfo] = [
            // Own overlay window -> must be ignored
            CapturableWindowInfo(
                windowID: 1, ownerPID: myPID, ownerName: "xcap",
                bundleIdentifier: "com.xcap.app", title: "", layer: 0, alpha: 1,
                appKitFrame: displayFrame
            ),
            // Invisible IME window -> ignored (alpha == 0, layer huge)
            CapturableWindowInfo(
                windowID: 2, ownerPID: 101, ownerName: "搜狗输入法",
                bundleIdentifier: "com.sogou.ime", title: "", layer: 2147483629, alpha: 0,
                appKitFrame: CGRect(x: 200, y: 200, width: 50, height: 50)
            ),
            // Localized Chinese Dock full-screen layer-20 window -> must be ignored!
            CapturableWindowInfo(
                windowID: 3, ownerPID: 102, ownerName: "程序坞",
                bundleIdentifier: "com.apple.dock", title: "", layer: 20, alpha: 1,
                appKitFrame: displayFrame
            ),
            // MenuBar at layer 24 -> ignored
            CapturableWindowInfo(
                windowID: 4, ownerPID: 0, ownerName: "Window Server",
                bundleIdentifier: nil, title: "Menubar", layer: 24, alpha: 1,
                appKitFrame: CGRect(x: 0, y: 1050, width: 1920, height: 30)
            ),
            // Frontmost app window (Safari)
            CapturableWindowInfo(
                windowID: 10, ownerPID: 200, ownerName: "Safari",
                bundleIdentifier: "com.apple.Safari", title: "Docs", layer: 0, alpha: 1,
                appKitFrame: CGRect(x: 200, y: 200, width: 600, height: 500)
            ),
            // Background app window (Chrome), overlapping Safari
            CapturableWindowInfo(
                windowID: 11, ownerPID: 201, ownerName: "Google Chrome",
                bundleIdentifier: "com.google.Chrome", title: "Browser", layer: 0, alpha: 1,
                appKitFrame: CGRect(x: 100, y: 100, width: 1000, height: 800)
            ),
        ]

        // Overlap region hits frontmost window (Safari, id 10)
        let overlapHit = WindowHitTester.hitTest(
            globalPoint: CGPoint(x: 400, y: 400),
            displayFrame: displayFrame,
            orderedWindows: windows,
            excludingPID: myPID
        )
        XCTAssertEqual(overlapHit?.window.windowID, 10)

        // Outside Safari but inside Chrome hits Chrome (id 11)
        let backHit = WindowHitTester.hitTest(
            globalPoint: CGPoint(x: 950, y: 500),
            displayFrame: displayFrame,
            orderedWindows: windows,
            excludingPID: myPID
        )
        XCTAssertEqual(backHit?.window.windowID, 11)

        // Empty desktop region hits nil (so controller enters full-screen pending state)
        let emptyDesktopHit = WindowHitTester.hitTest(
            globalPoint: CGPoint(x: 1500, y: 500),
            displayFrame: displayFrame,
            orderedWindows: windows,
            excludingPID: myPID
        )
        XCTAssertNil(emptyDesktopHit)
    }

    // MARK: - CaptureStateMachine Tests

    func testClickOnHoveredWindowEntersPreview() {
        let displayID: CGDirectDisplayID = 1
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let windowRect = CGRect(x: 200, y: 200, width: 600, height: 400)
        let windowTarget = HoverTarget(
            displayID: displayID,
            localRect: windowRect,
            kind: .window(windowID: 42, title: "Editor", ownerName: "Xcode")
        )

        var sm = CaptureStateMachine()
        sm.handleMouseMoved(target: windowTarget)
        sm.handleMouseDown(displayID: displayID, localPoint: CGPoint(x: 350, y: 350), fallbackTarget: windowTarget)
        // Slight 2pt jitter stays below drag threshold -> still treated as a click
        sm.handleMouseDragged(displayID: displayID, localPoint: CGPoint(x: 351.5, y: 351), displayBounds: bounds)
        sm.handleMouseUp(displayID: displayID, localPoint: CGPoint(x: 351.5, y: 351), displayBounds: bounds)

        XCTAssertEqual(sm.phase, .previewing(displayID: displayID, localRect: windowRect, kind: windowTarget.kind))
    }

    func testClickOnEmptyDesktopEntersFullScreenPreview() {
        let displayID: CGDirectDisplayID = 1
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let fullTarget = HoverTarget(displayID: displayID, localRect: bounds, kind: .fullScreen)

        var sm = CaptureStateMachine()
        sm.handleMouseMoved(target: fullTarget)
        sm.handleMouseDown(displayID: displayID, localPoint: CGPoint(x: 1800, y: 900), fallbackTarget: fullTarget)
        sm.handleMouseUp(displayID: displayID, localPoint: CGPoint(x: 1800, y: 900), displayBounds: bounds)

        XCTAssertEqual(sm.phase, .previewing(displayID: displayID, localRect: bounds, kind: .fullScreen))
    }

    func testDragFromOverWindowCapturesCustomRegionAndLocksPreview() {
        let displayID: CGDirectDisplayID = 1
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let windowTarget = HoverTarget(
            displayID: displayID,
            localRect: CGRect(x: 0, y: 0, width: 1000, height: 800),
            kind: .window(windowID: 7, title: "Win", ownerName: "App")
        )

        var sm = CaptureStateMachine()
        sm.handleMouseMoved(target: windowTarget)
        sm.handleMouseDown(displayID: displayID, localPoint: CGPoint(x: 500, y: 500), fallbackTarget: windowTarget)
        // Drag upward-left (reverse direction)
        sm.handleMouseDragged(displayID: displayID, localPoint: CGPoint(x: 300, y: 650), displayBounds: bounds)
        guard case let .dragging(_, _, _, dragRect) = sm.phase else {
            return XCTFail("Expected .dragging phase")
        }
        XCTAssertEqual(dragRect, CGRect(x: 300, y: 500, width: 200, height: 150))

        sm.handleMouseUp(displayID: displayID, localPoint: CGPoint(x: 250, y: 700), displayBounds: bounds)
        let expectedPreviewRect = CGRect(x: 250, y: 500, width: 250, height: 200)
        XCTAssertEqual(sm.phase, .previewing(displayID: displayID, localRect: expectedPreviewRect, kind: .region))

        // Further mouse moves during preview must not alter the frozen preview state
        sm.handleMouseMoved(target: HoverTarget(displayID: displayID, localRect: bounds, kind: .fullScreen))
        XCTAssertEqual(sm.phase, .previewing(displayID: displayID, localRect: expectedPreviewRect, kind: .region))
    }

    func testRightClickCancelAllowedOnlyInSelectionStates() {
        let displayID: CGDirectDisplayID = 1
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let target = HoverTarget(displayID: displayID, localRect: bounds, kind: .fullScreen)

        var sm = CaptureStateMachine()
        // Hovering -> right-click cancels
        XCTAssertTrue(sm.shouldCancelOnRightClick)
        sm.handleMouseMoved(target: target)
        XCTAssertTrue(sm.shouldCancelOnRightClick)

        // MouseDownPending -> right-click cancels
        sm.handleMouseDown(displayID: displayID, localPoint: CGPoint(x: 100, y: 100), fallbackTarget: target)
        XCTAssertTrue(sm.shouldCancelOnRightClick)

        // Dragging -> right-click cancels
        sm.handleMouseDragged(displayID: displayID, localPoint: CGPoint(x: 300, y: 300), displayBounds: bounds)
        XCTAssertTrue(sm.shouldCancelOnRightClick)

        // Previewing -> right-click does not cancel (use ✕ button or ESC)
        sm.handleMouseUp(displayID: displayID, localPoint: CGPoint(x: 300, y: 300), displayBounds: bounds)
        XCTAssertFalse(sm.shouldCancelOnRightClick)
    }

    // MARK: - Localization Tests

    func testLanguageResolutionAndBilingualStrings() {
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-Hans-CN", "en-US"]), .chinese)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["zh-Hant-TW", "en"]), .chinese)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["en-US", "zh-Hans-CN"]), .english)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["ja-JP", "zh-Hans"]), .chinese)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: ["fr-FR", "de-DE"]), .english)
        XCTAssertEqual(AppLanguage.resolve(preferredLanguages: []), .english)

        let en = L10n(language: .english)
        XCTAssertEqual(en.menuCaptureScreen, "Capture Screen")
        XCTAssertEqual(en.menuQuit, "Quit xcap")
        XCTAssertEqual(en.badgeFullScreen, "Full Screen")
        XCTAssertEqual(en.badgeWindow, "Window")

        let zh = L10n(language: .chinese)
        XCTAssertEqual(zh.menuCaptureScreen, "开始截图")
        XCTAssertEqual(zh.menuQuit, "退出 xcap")
        XCTAssertEqual(zh.badgeFullScreen, "全屏")
        XCTAssertEqual(zh.badgeWindow, "窗口")
    }

    // MARK: - ToolbarLayout Tests

    func testToolbarPlacementNormalAndClampedFullScreen() {
        let displayBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let barSize = CGSize(width: 94, height: 40)

        // Normal middle selection: toolbar sits directly below bottom-right corner
        let midRect = CGRect(x: 400, y: 300, width: 500, height: 400)
        let normalBar = ToolbarLayout.actionBarFrame(for: midRect, barSize: barSize, in: displayBounds)
        XCTAssertEqual(normalBar, CGRect(x: 900 - 94, y: 300 - 8 - 40, width: 94, height: 40))

        // Full-screen selection: toolbar tucks inside bottom-right corner within display bounds
        let fullBar = ToolbarLayout.actionBarFrame(for: displayBounds, barSize: barSize, in: displayBounds)
        XCTAssertEqual(fullBar, CGRect(x: 1920 - 94 - 12, y: 12, width: 94, height: 40))
        XCTAssertTrue(displayBounds.contains(fullBar))

        // Tiny selection near bottom-left corner: toolbar stays clamped inside display bounds
        let tinyBottomLeft = CGRect(x: 4, y: 4, width: 20, height: 20)
        let clampedBar = ToolbarLayout.actionBarFrame(for: tinyBottomLeft, barSize: barSize, in: displayBounds)
        XCTAssertGreaterThanOrEqual(clampedBar.minX, 8)
        XCTAssertGreaterThanOrEqual(clampedBar.minY, 8)
        XCTAssertTrue(displayBounds.contains(clampedBar))
    }

    // MARK: - Image Cropping & Clipboard Tests

    func testRetinaQuadrantCropAndPasteboardWrite() throws {
        // Build a 200x100 px (representing 100x50 pt @2x) image with 4 distinct solid quadrants:
        // Top-left (CGImage y=0..50, x=0..100): Red
        // Top-right (CGImage y=0..50, x=100..200): Green
        // Bottom-left (CGImage y=50..100, x=0..100): Blue
        // Bottom-right (CGImage y=50..100, x=100..200): Yellow
        let fullImage = try makeQuadrantTestImage(width: 200, height: 100)
        let displaySize = CGSize(width: 100, height: 50)

        // Crop AppKit top-left quadrant: x=0..50, y=25..50 -> must yield solid RED pixels
        let redCrop = try XCTUnwrap(
            ImageClipboard.crop(
                displayImage: fullImage,
                localRect: CGRect(x: 0, y: 25, width: 50, height: 25),
                displaySize: displaySize
            )
        )
        XCTAssertEqual(redCrop.width, 100)
        XCTAssertEqual(redCrop.height, 50)
        let redPixel = try sampleCenterPixelRGBA(of: redCrop)
        XCTAssertGreaterThan(redPixel.r, 240)
        XCTAssertLessThan(redPixel.g, 15)
        XCTAssertLessThan(redPixel.b, 15)

        // Crop AppKit bottom-right quadrant: x=50..100, y=0..25 -> must yield solid YELLOW pixels
        let yellowCrop = try XCTUnwrap(
            ImageClipboard.crop(
                displayImage: fullImage,
                localRect: CGRect(x: 50, y: 0, width: 50, height: 25),
                displaySize: displaySize
            )
        )
        let yellowPixel = try sampleCenterPixelRGBA(of: yellowCrop)
        XCTAssertGreaterThan(yellowPixel.r, 240)
        XCTAssertGreaterThan(yellowPixel.g, 240)
        XCTAssertLessThan(yellowPixel.b, 15)

        // Verify NSPasteboardItem payload (PNG prioritized first + TIFF fallback, Retina DPI preserved)
        let item = try XCTUnwrap(ImageClipboard.makePasteboardItem(cgImage: redCrop, scaleFactor: 2.0))
        XCTAssertEqual(item.types.first, .png)
        XCTAssertTrue(item.types.contains(.tiff))

        let pngData = try XCTUnwrap(item.data(forType: .png))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(pngData as CFData, nil))
        let decoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(decoded.width, 100)
        XCTAssertEqual(decoded.height, 50)

        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let dpiWidth = (props[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 0
        let dpiHeight = (props[kCGImagePropertyDPIHeight] as? NSNumber)?.doubleValue ?? 0
        XCTAssertEqual(dpiWidth, 144.0, accuracy: 1.0)
        XCTAssertEqual(dpiHeight, 144.0, accuracy: 1.0)

        let tiffData = try XCTUnwrap(item.data(forType: .tiff))
        let nsImage = try XCTUnwrap(NSImage(data: tiffData))
        XCTAssertEqual(nsImage.size.width, 50, accuracy: 0.5)
        XCTAssertEqual(nsImage.size.height, 25, accuracy: 0.5)

        // When running outside a restricted sandbox with pasteboard daemon access, also verify live NSPasteboard round-trip.
        let testPasteboard = NSPasteboard.withUniqueName()
        defer { testPasteboard.releaseGlobally() }
        if ImageClipboard.writeToPasteboard(cgImage: redCrop, scaleFactor: 2.0, pasteboard: testPasteboard) {
            XCTAssertNotNil(testPasteboard.data(forType: .png))
            XCTAssertNotNil(testPasteboard.data(forType: .tiff))
            XCTAssertNotNil(NSImage(pasteboard: testPasteboard))
        }
    }

    // MARK: - Helpers

    private func makeQuadrantTestImage(width: Int, height: Int) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        let hw = CGFloat(width / 2)
        let hh = CGFloat(height / 2)

        // Remember CGContext origin is bottom-left:
        // Top-left (y=hh..height): Red
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: hh, width: hw, height: hh))

        // Top-right (y=hh..height): Green
        ctx.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: hw, y: hh, width: hw, height: hh))

        // Bottom-left (y=0..hh): Blue
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: hw, height: hh))

        // Bottom-right (y=0..hh): Yellow
        ctx.setFillColor(red: 1, green: 1, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: hw, y: 0, width: hw, height: hh))

        return try XCTUnwrap(ctx.makeImage())
    }

    private func sampleCenterPixelRGBA(of image: CGImage) throws -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var pixel: [UInt8] = [0, 0, 0, 0]
        let ctx = try XCTUnwrap(
            CGContext(
                data: &pixel,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        let cx = image.width / 2
        let cy = image.height / 2
        let onePixel = try XCTUnwrap(image.cropping(to: CGRect(x: cx, y: cy, width: 1, height: 1)))
        ctx.draw(onePixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (pixel[0], pixel[1], pixel[2], pixel[3])
    }
}

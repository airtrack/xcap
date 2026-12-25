# xcap

**English** | [简体中文](README.zh.md)

A native macOS menu bar screenshot utility built with Swift, AppKit, and ScreenCaptureKit.

## Features

- **Menu Bar Only**: Runs with no default window and no Dock icon (`LSUIElement`), showing a single status bar icon with a dropdown menu (`Capture Screen` and `Quit xcap`).
- **Automatic Bilingual UI**: Automatically switches menu items, overlay badges, toolbar tooltips, and permission prompts between English and Simplified Chinese based on the macOS system language.
- **Global Shortcut (`⌃⌘A`)**: Press `Ctrl+Cmd+A` from any app to enter capture mode. Press `ESC` at any time to exit, or right-click during selection to cancel immediately.
- **Three Capture Modes**:
  - **Window Capture**: Hover over any application window to highlight it, then left-click to capture.
  - **Full-Screen Capture**: When not hovering over an application window (desktop, menu bar, or Dock area), left-click to capture the full display.
  - **Region Capture**: Press and drag the left mouse button to select a custom rectangle, then release to capture.
- **In-Place Preview**: Freezes the screen cleanly without flicker or app switching. A floating action bar appears at the bottom-right corner of the captured area with a Discard (`✕`) button on the left and a Complete (`✅`) button on the right (`ESC` discards, `Return` confirms).
- **Instant Clipboard Paste (`⌘V`)**: Completed captures are written to `NSPasteboard.general` as both PNG (with Retina DPI metadata) and TIFF, ready to paste directly into any image-capable input field.
- **SVG App Icon**: Driven by a standalone white-background vector source (`Packaging/AppIcon.svg`), compiled into all standard macOS `.icns` icon resolutions during packaging.

## Build & Run

```bash
# Run unit tests
swift test

# Generate AppIcon.icns from SVG and package release dist/xcap.app
./scripts/build-app.sh

# Launch the app
open dist/xcap.app
```

> On first capture, macOS will ask for **Screen Recording** permission (**System Settings → Privacy & Security → Screen & System Audio Recording → enable `xcap`**).

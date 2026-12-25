import Carbon
import Foundation
import OSLog

private let hotKeyLogger = Logger(subsystem: "com.xcap.app", category: "GlobalHotKey")

/// Manages Carbon global hotkeys (`RegisterEventHotKey`) without requiring Accessibility permissions:
/// - Permanent: `Ctrl+Cmd+A` to start capture
/// - Session-scoped: `ESC` to exit capture/preview mode
/// - Preview-scoped: `Return` / `Keypad Enter` to confirm capture
@MainActor
final class GlobalHotKeyManager {
    nonisolated fileprivate static let hotKeySignature: OSType = 0x5843_4150 // 'XCAP'

    fileprivate enum HotKeyID: UInt32 {
        case triggerCapture = 1
        case cancelSession = 2
        case confirmReturn = 3
        case confirmKeypadEnter = 4
    }

    var onTriggerCapture: (@MainActor () -> Void)?
    var onCancelSession: (@MainActor () -> Void)?
    var onConfirmPreview: (@MainActor () -> Void)?

    private var eventHandlerRef: EventHandlerRef?
    private var captureHotKeyRef: EventHotKeyRef?
    private var escapeHotKeyRef: EventHotKeyRef?
    private var returnHotKeyRef: EventHotKeyRef?
    private var keypadEnterHotKeyRef: EventHotKeyRef?

    init() {}

    @discardableResult
    func registerControlCommandA() -> Bool {
        guard ensureEventHandlerInstalled() else {
            return false
        }

        if let captureHotKeyRef {
            UnregisterEventHotKey(captureHotKeyRef)
            self.captureHotKeyRef = nil
        }

        let status = registerKey(
            keyCode: UInt32(kVK_ANSI_A),
            modifiers: UInt32(controlKey | cmdKey),
            id: .triggerCapture,
            outRef: &captureHotKeyRef
        )
        if status != noErr {
            hotKeyLogger.error("RegisterEventHotKey Ctrl+Cmd+A failed with OSStatus \(status)")
            return false
        }

        hotKeyLogger.info("Registered global hotkey Ctrl+Cmd+A")
        return true
    }

    /// Registers global `ESC` for the duration of an active capture session so ESC always cancels
    /// even when the overlay is a non-activating panel and another app retains focus.
    func registerEscapeHotKey() {
        guard escapeHotKeyRef == nil, ensureEventHandlerInstalled() else {
            return
        }
        let status = registerKey(
            keyCode: UInt32(kVK_Escape),
            modifiers: 0,
            id: .cancelSession,
            outRef: &escapeHotKeyRef
        )
        if status != noErr {
            hotKeyLogger.warning("RegisterEventHotKey ESC failed with OSStatus \(status)")
        }
    }

    /// Registers global `Return` and `Keypad Enter` while in-place preview is active.
    func registerConfirmHotKeys() {
        guard ensureEventHandlerInstalled() else { return }

        if returnHotKeyRef == nil {
            let status = registerKey(
                keyCode: UInt32(kVK_Return),
                modifiers: 0,
                id: .confirmReturn,
                outRef: &returnHotKeyRef
            )
            if status != noErr {
                hotKeyLogger.warning("RegisterEventHotKey Return failed with OSStatus \(status)")
            }
        }

        if keypadEnterHotKeyRef == nil {
            let status = registerKey(
                keyCode: UInt32(kVK_ANSI_KeypadEnter),
                modifiers: 0,
                id: .confirmKeypadEnter,
                outRef: &keypadEnterHotKeyRef
            )
            if status != noErr {
                hotKeyLogger.warning("RegisterEventHotKey KeypadEnter failed with OSStatus \(status)")
            }
        }
    }

    /// Unregisters temporary session hotkeys (`ESC`, `Return`, `Keypad Enter`), leaving `Ctrl+Cmd+A` active.
    func unregisterSessionHotKeys() {
        if let escapeHotKeyRef {
            UnregisterEventHotKey(escapeHotKeyRef)
            self.escapeHotKeyRef = nil
        }
        if let returnHotKeyRef {
            UnregisterEventHotKey(returnHotKeyRef)
            self.returnHotKeyRef = nil
        }
        if let keypadEnterHotKeyRef {
            UnregisterEventHotKey(keypadEnterHotKeyRef)
            self.keypadEnterHotKeyRef = nil
        }
    }

    /// Unregisters all hotkeys and removes the Carbon event handler on app termination.
    func unregisterAll() {
        unregisterSessionHotKeys()
        if let captureHotKeyRef {
            UnregisterEventHotKey(captureHotKeyRef)
            self.captureHotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    private func ensureEventHandlerInstalled() -> Bool {
        if eventHandlerRef != nil {
            return true
        }
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            globalHotKeyCallback,
            1,
            &eventSpec,
            userData,
            &eventHandlerRef
        )
        if status != noErr {
            hotKeyLogger.error("InstallEventHandler failed with OSStatus \(status)")
            return false
        }
        return true
    }

    private func registerKey(
        keyCode: UInt32,
        modifiers: UInt32,
        id: HotKeyID,
        outRef: inout EventHotKeyRef?
    ) -> OSStatus {
        let hotKeyID = EventHotKeyID(
            signature: Self.hotKeySignature,
            id: id.rawValue
        )
        return RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &outRef
        )
    }

    fileprivate func dispatchMatchedHotKey(id: HotKeyID) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch id {
            case .triggerCapture:
                self.onTriggerCapture?()
            case .cancelSession:
                self.onCancelSession?()
            case .confirmReturn, .confirmKeypadEnter:
                self.onConfirmPreview?()
            }
        }
    }
}

private func globalHotKeyCallback(
    _ nextHandler: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else {
        return OSStatus(eventNotHandledErr)
    }

    var incomingID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &incomingID
    )
    guard status == noErr,
          incomingID.signature == GlobalHotKeyManager.hotKeySignature,
          let matchedID = GlobalHotKeyManager.HotKeyID(rawValue: incomingID.id) else {
        return OSStatus(eventNotHandledErr)
    }

    let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
    MainActor.assumeIsolated {
        manager.dispatchMatchedHotKey(id: matchedID)
    }
    return noErr
}

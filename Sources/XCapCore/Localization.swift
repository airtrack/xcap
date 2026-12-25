import Foundation

/// Supported UI languages for xcap, resolved automatically from macOS system language preferences.
public enum AppLanguage: Equatable, Sendable {
    case english
    case chinese

    /// Resolves the preferred language from an ordered list of BCP-47 language identifiers
    /// (such as `Locale.preferredLanguages`). Defaults to English when no Chinese preference
    /// takes precedence.
    public static func resolve(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        for identifier in preferredLanguages {
            let lower = identifier.lowercased()
            if lower.hasPrefix("zh") {
                return .chinese
            }
            if lower.hasPrefix("en") {
                return .english
            }
        }
        return .english
    }
}

/// Centralized bilingual (English & Simplified Chinese) UI strings for xcap.
public struct L10n: Sendable {
    public let language: AppLanguage

    public init(language: AppLanguage = AppLanguage.resolve()) {
        self.language = language
    }

    public static var current: L10n {
        L10n(language: AppLanguage.resolve())
    }

    // MARK: - Menu Bar

    public var statusBarToolTip: String {
        switch language {
        case .english: return "xcap (⌃⌘A to capture)"
        case .chinese: return "xcap (⌃⌘A 截图)"
        }
    }

    public var menuCaptureScreen: String {
        switch language {
        case .english: return "Capture Screen"
        case .chinese: return "开始截图"
        }
    }

    public var menuOpenScreenRecordingSettings: String {
        switch language {
        case .english: return "Open Screen Recording Settings…"
        case .chinese: return "打开屏幕录制权限设置…"
        }
    }

    public var menuHotKeyConflictWarning: String {
        switch language {
        case .english: return "Shortcut ⌃⌘A is already in use"
        case .chinese: return "快捷键 ⌃⌘A 已被其他应用占用"
        }
    }

    public var menuQuit: String {
        switch language {
        case .english: return "Quit xcap"
        case .chinese: return "退出 xcap"
        }
    }

    // MARK: - Capture Overlay Badges

    public var badgeFullScreen: String {
        switch language {
        case .english: return "Full Screen"
        case .chinese: return "全屏"
        }
    }

    public var badgeWindow: String {
        switch language {
        case .english: return "Window"
        case .chinese: return "窗口"
        }
    }

    // MARK: - Preview Action Toolbar

    public var discardToolTip: String {
        switch language {
        case .english: return "Discard (ESC)"
        case .chinese: return "放弃截图 (ESC)"
        }
    }

    public var discardAccessibilityLabel: String {
        switch language {
        case .english: return "Discard screenshot"
        case .chinese: return "放弃截图"
        }
    }

    public var confirmToolTip: String {
        switch language {
        case .english: return "Complete Capture (Return)"
        case .chinese: return "完成截图 (Return)"
        }
    }

    public var confirmAccessibilityLabel: String {
        switch language {
        case .english: return "Complete screenshot"
        case .chinese: return "完成截图"
        }
    }

    // MARK: - Screen Recording Permission Alert

    public var permissionAlertTitle: String {
        switch language {
        case .english: return "xcap Needs Screen Recording Permission"
        case .chinese: return "xcap 需要“屏幕录制”权限"
        }
    }

    public var permissionAlertMessage: String {
        switch language {
        case .english:
            return "Enable xcap in System Settings → Privacy & Security → Screen & System Audio Recording, then press ⌃⌘A again."
        case .chinese:
            return "请在“系统设置 → 隐私与安全性 → 录屏与系统录音”中勾选 xcap，然后重新按下 ⌃⌘A 进行截图。"
        }
    }

    public var permissionAlertOpenSettings: String {
        switch language {
        case .english: return "Open System Settings"
        case .chinese: return "打开系统设置"
        }
    }

    public var permissionAlertCancel: String {
        switch language {
        case .english: return "Cancel"
        case .chinese: return "取消"
        }
    }
}

import Foundation
import ServāreCore
import UserNotifications

nonisolated enum IOSNotificationPreferences {
    static let shortcutResultCategory = "SERVARE_SHORTCUT_RESULT"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard
    }

    static var copyNotificationsEnabled: Bool {
        defaults.object(forKey: "enableCopyNotifications") as? Bool ?? true
    }

    static func copyContent(interactive: Bool) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "Clipboard Changed"
        content.body = interactive
            ? "Swipe down or tap to save to Servāre."
            : "New clipboard content is available."
        content.sound = .default
        content.userInfo = ["servareEvent": "clipboardChanged"]
        if interactive { content.categoryIdentifier = "CLIPBOARD_CATEGORY" }
        return content
    }

    static func shortcutSaveContent(added: Bool?, failure: String? = nil) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "Servāre Shortcut Result"
        content.categoryIdentifier = shortcutResultCategory
        content.sound = .default
        if let failure {
            content.subtitle = "Not Saved"
            content.body = failure
        } else if added == true {
            content.subtitle = "Saved"
            content.body = "Item saved to Servāre."
        } else {
            content.subtitle = "Already Saved"
            content.body = "This item is already in Servāre. No duplicate was added."
        }
        content.userInfo = ["servareEvent": "shortcutSaveResult",
                            "saved": added == true, "alreadySaved": added == false && failure == nil]
        return content
    }

    static func notifyShortcutSave(added: Bool? = nil, error: Error? = nil) async {
        guard defaults.bool(forKey: "enableShortcutNotifications") else { return }
        let failure: String?
        if let error = error as? ServareShortcutError {
            failure = String(localized: error.localizedStringResource)
        } else {
            failure = error?.localizedDescription
        }
        let content = shortcutSaveContent(added: added, failure: failure)
        do {
            try await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: "SERVARE_SHORTCUT_SAVE_RESULT", content: content, trigger: nil)
            )
        } catch {
            SharedLogger.log("[Shortcuts] Could not deliver save result notification: \(error)")
        }
    }
}

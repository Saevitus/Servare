import ObjectiveC
import ServāreCore
import UIKit
import UserNotifications

final class ClipboardMonitor: NSObject, UNUserNotificationCenterDelegate {
    private var lastCount: Int?
    private var savedCount: Int?
    private var captureCount: Int?
    private var captureTask: Task<Void, Never>?
    private let store: ClipboardStore
    private let historyChanged: () -> Void

    init(store: ClipboardStore, historyChanged: @escaping () -> Void) {
        self.store = store
        self.historyChanged = historyChanged
        super.init()
        authorize()
        observe()
        UNUserNotificationCenter.current().delegate = self
    }

    private func authorize() {
        let nc = UNUserNotificationCenter.current()

        let category = UNNotificationCategory(
            identifier: "CLIPBOARD_CATEGORY", actions: [], intentIdentifiers: [], options: [])
        nc.setNotificationCategories([category])

        nc.requestAuthorization(options: [.alert, .sound, .badge]) { _, error in
            if let error {
                SharedLogger.log("Notification permission error: \(error)")
            }
        }
    }

    private func observe() {
        // the private listener only fires while ios lets the app run
        #if !targetEnvironment(simulator)
            let selector = NSSelectorFromString("beginListeningToPasteboardChangeNotifications")
            if let connection = NSClassFromString("PBServerConnection"),
                class_getClassMethod(connection, selector) != nil {
                _ = (connection as AnyObject).perform(selector)
            }
        #endif

        NotificationCenter.default.addObserver(
            self, selector: #selector(pasteboardChanged),
            name: UIPasteboard.changedNotification, object: nil)

        let name = "com.apple.pasteboard.changed"
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pasteboardChanged),
            name: Notification.Name(name),
            object: nil
        )
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func pasteboardChanged() {
        DispatchQueue.main.async {
            if UIApplication.shared.applicationState == .active {
                self.captureClipboard()
                return
            }
            guard IOSNotificationPreferences.copyNotificationsEnabled else { return }

            if let root = SharedContainer.groupURL, KeyboardActivity.isActive(root: root) { return }
            self.notify()
        }
    }

    func didCopySavedItem() {
        let count = UIPasteboard.general.changeCount
        savedCount = count
        ClipboardCaptureRecord.markSaved(count)
        captureTask?.cancel()
        captureCount = nil
        captureTask = nil
    }

    func captureClipboard() {
        guard UIApplication.shared.applicationState == .active else { return }
        let board = UIPasteboard.general
        let count = board.changeCount
        guard captureCount != count else { return }
        guard savedCount != count, !ClipboardCaptureRecord.contains(count) else {
            historyChanged()
            return
        }

        captureTask?.cancel()
        captureCount = count
        captureTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if captureCount == count {
                    captureCount = nil
                    captureTask = nil
                }
            }
            let providers = board.itemProviders
            guard !providers.isEmpty else { return }
            let limits = ClipboardLimits(defaults:
                UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard)
            var failed = false
            for provider in providers {
                do {
                    let item = try await ClipboardItemLoader.load(provider, limit: limits.mediaBytes)
                    try Task.checkCancellation()
                    let store = store
                    _ = try await Task.detached {
                        try ClipboardHistory.saveImported(item, changeCount: Int64(count),
                            to: store, policy: .keepExisting, limits: limits)
                    }.value
                } catch is CancellationError {
                    return
                } catch {
                    failed = true
                    SharedLogger.log("App clipboard capture failed: \(error)")
                }
            }
            guard !Task.isCancelled else { return }
            if !failed {
                ClipboardCaptureRecord.markSaved(count)
                savedCount = count
            }
            historyChanged()
        }
    }

    private func notify() {
        let count = UIPasteboard.general.changeCount
        guard lastCount != count else { return }
        do {
            // the automation can start as soon as the banner appears
            try PendingClipboardEvent().record(changeCount: count)
            lastCount = count
        } catch {
            SharedLogger.log("[ClipboardMonitor] Could not record pending copy event: \(error)")
            return
        }
        let interactive = IOSNotificationPreferences.defaults.bool(forKey: "enableInteractiveCopyNotifications")
        let content = IOSNotificationPreferences.copyContent(interactive: interactive)

        let req = UNNotificationRequest(identifier: "CLIPBOARD_CHANGED", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    func userNotificationCenter(
        _ nc: UNUserNotificationCenter, willPresent note: UNNotification,
        withCompletionHandler reply: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let category = note.request.content.categoryIdentifier
        reply(category == IOSNotificationPreferences.shortcutResultCategory
            ? [.banner, .list, .sound] : [])
    }

}

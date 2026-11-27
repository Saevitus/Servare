#if os(iOS)
    import AppIntents
    import UIKit

    struct GetPendingSaevItClipboardEventIntent: AppIntent {
        static let title: LocalizedStringResource = "Get Pending Clipboard Event"
        static let description = IntentDescription(
            "Return true once for a new Servāre copy event, then consume it. Use If Result is true before Get Clipboard and Save Item. Does not read clipboard contents, save items, open the app, or send notifications."
        )

        static var parameterSummary: some ParameterSummary {
            Summary("Get and consume a pending Servāre clipboard event")
        }

        func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
            let count = await MainActor.run { UIPasteboard.general.changeCount }
            let pending = try PendingClipboardEvent().consume(matching: count)
            return .result(value: pending)
        }
    }

    struct SavePendingSaevItClipboardEventIntent: AppIntent {
        static let title: LocalizedStringResource = "Save Pending Clipboard Event to Servāre"
        static let description = IntentDescription(
            "Use after Get Clipboard in an unfiltered Servāre notification automation. Saves only when a new copy event is pending. Repeated triggers silently return false, without result notifications."
        )

        @Parameter(title: "Clipboard Item", supportedTypeIdentifiers: ["public.item"])
        var item: IntentFile

        static var parameterSummary: some ParameterSummary {
            Summary("Save \(\.$item) only for a pending Servāre copy event")
        }

        func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
            let count = await MainActor.run { UIPasteboard.general.changeCount }
            guard try PendingClipboardEvent().consume(matching: count) else {
                return .result(value: false)
            }
            do {
                let added = try await ShortcutClipboardStore.shared.saveFile(item)
                await IOSNotificationPreferences.notifyShortcutSave(added: added)
                return .result(value: added)
            } catch {
                await IOSNotificationPreferences.notifyShortcutSave(error: error)
                throw error
            }
        }
    }
#endif

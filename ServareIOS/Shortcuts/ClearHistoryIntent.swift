import AppIntents

struct ClearSaevItHistoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Clear Servāre History"
    static let description = IntentDescription(
        "Permanently remove saved clipboard history and its media after confirmation. The current system clipboard is unchanged."
    )

    func perform() async throws -> some IntentResult {
        try await requestConfirmation()
        try await ShortcutClipboardStore.shared.clear()
        return .result()
    }
}

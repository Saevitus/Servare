import AppIntents

struct SaveSaevItItemIntent: AppIntent {
    static let title: LocalizedStringResource = "Save Item to Servāre"
    static let description = IntentDescription(
        "Save text, an image, or a file passed from another Shortcuts action.")
    @Parameter(title: "Item", supportedTypeIdentifiers: ["public.item"])
    var item: IntentFile

    static var parameterSummary: some ParameterSummary { Summary("Save \(\.$item) to Servāre") }

    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        do {
            let added = try await ShortcutClipboardStore.shared.saveFile(item)
            #if os(iOS)
                await IOSNotificationPreferences.notifyShortcutSave(added: added)
            #endif
            return .result(value: added)
        } catch {
            #if os(iOS)
                await IOSNotificationPreferences.notifyShortcutSave(error: error)
            #endif
            throw error
        }
    }
}

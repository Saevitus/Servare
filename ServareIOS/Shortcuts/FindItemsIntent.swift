import AppIntents

struct FindSaevItItemsIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Clipboard Items in Servāre"
    static let description = IntentDescription(
        "Return recent matching items, newest first. Text items return text files; images and files keep their original data."
    )
    @Parameter(title: "Search Text", default: "")
    var query: String
    @Parameter(title: "Maximum Results", default: 50, inclusiveRange: (1, 500))
    var limit: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Find items in Servāre matching \(\.$query)") { \.$limit }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let items = try await ShortcutClipboardStore.shared.find(query: query, limit: limit)
        return .result(value: items)
    }
}

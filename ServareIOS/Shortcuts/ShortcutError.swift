import AppIntents

nonisolated enum ServareShortcutError: Error, CustomLocalizedStringResourceConvertible {
    case emptyInput, clipboardUnavailable, mediaTooLarge, invalidImage, missingMedia, invalidLimit

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .emptyInput: "No content was provided."
        case .clipboardUnavailable:
            "The clipboard is empty or unavailable. Allow clipboard access, or pass content to Save Item instead."
        case .mediaTooLarge: "This item exceeds the maximum media size in Servāre Settings."
        case .invalidImage: "The supplied file could not be read as an image."
        case .missingMedia: "A saved media file is no longer available."
        case .invalidLimit: "Choose a result limit between 1 and 500."
        }
    }
}

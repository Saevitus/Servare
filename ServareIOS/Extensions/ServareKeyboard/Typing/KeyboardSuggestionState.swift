import Foundation
import KeyboardKit
import Observation

@Observable
final class SuggestionState {
    var suggestions: [AutocompleteSuggestion] = []
    var hasText = false
    var previewedCharacter: String?
    var clipboardOpen = false
    var clipboardSearch = false
    var clipboardText = ""
    var emojiSearch = false
    var isSearching: Bool { emojiSearch || clipboardSearch }

    var emojiText = "" {
        didSet {
            let query = emojiText.trimmingCharacters(in: .whitespacesAndNewlines)
            emojis = query.isEmpty
                ? [] : Array(Self.catalog.matching(query).prefix(60))
        }
    }
    var emojis: [Emoji] = []

    func append(_ text: String) {
        if clipboardSearch {
            clipboardText.append(text)
        } else {
            emojiText.append(text)
        }
    }

    func backspace() {
        if clipboardSearch {
            if !clipboardText.isEmpty {
                clipboardText.removeLast()
            }
            return
        }
        if !emojiText.isEmpty {
            emojiText.removeLast()
        }
    }

    private static let catalog: [Emoji] = {
        var seen = Set<Emoji>()
        return EmojiCategory.standardCategories.flatMap(\.emojis).filter {
            seen.insert($0).inserted
        }
    }()
}

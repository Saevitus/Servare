import KeyboardKit
import ServāreCore
import SwiftUI
import UIKit

class WordSuggestions: AutocompleteService {
    var locale: Locale = .current
    var canIgnoreWords: Bool = false
    var canLearnWords: Bool = true
    var ignoredWords: [String] = []
    var learnedWords: [String] { dict.words }
    private let dict = PersonalDictionary()

    private let checker = UITextChecker()

    func hasIgnoredWord(_ word: String) -> Bool { false }
    func hasLearnedWord(_ word: String) -> Bool { dict.contains(word) }
    func ignoreWord(_ word: String) {}
    func learnWord(_ word: String) { dict.add(word) }
    func removeIgnoredWord(_ word: String) {}
    func unlearnWord(_ word: String) { dict.remove([word]) }

    func autocomplete(_ text: String) async throws -> AutocompleteResult {
        guard !text.isEmpty else {
            return AutocompleteResult(inputText: text, suggestions: [])
        }
        if Prefs.math, let math = KeyboardArithmetic.evaluateSuffix(text)
        {
            return AutocompleteResult(
                inputText: text,
                suggestions: [
                    AutocompleteSuggestion(
                        text: math.result, source: "math",
                        additionalInfo: ["expression": math.expression])
                ])
        }

        let ns = text as NSString
        var lastRange: NSRange?
        ns.enumerateSubstrings(
            in: NSRange(location: 0, length: ns.length), options: [.byWords, .reverse]
        ) {
            _, substringRange, _, stop in
            lastRange = substringRange
            stop.pointee = true
        }
        guard let range = lastRange, NSMaxRange(range) == ns.length else {
            return AutocompleteResult(inputText: text, suggestions: [])
        }
        try Task.checkCancellation()
        let word = ns.substring(with: range)
        let saved = learnedWords
        let isSaved = hasLearnedWord(word)
        let prefix = PersonalDictionary.normalized(word)
        let matches =
            Prefs.predictions
            ? saved.filter {
                let key = PersonalDictionary.normalized($0)
                return key.hasPrefix(prefix) && key != prefix
            }.sorted() : []
        let code = locale.language.languageCode?.identifier ?? "en"
        let requested = locale.identifier.replacingOccurrences(of: "-", with: "_")
        let (completions, guesses, misspelled) = await MainActor.run {
            let available = UITextChecker.availableLanguages
            let language =
                available.first { $0 == requested }
                ?? available.first { $0.hasPrefix(code) }
                ?? "en_US"
            let spellcheck =
                Prefs.spelling || Prefs.autocorrect
            let misspelled =
                !isSaved && spellcheck
                && checker.rangeOfMisspelledWord(
                    in: text, range: range, startingAt: range.location, wrap: false,
                    language: language
                ).location != NSNotFound
            return (
                Prefs.predictions
                    ? checker.completions(
                        forPartialWordRange: range, in: text, language: language) ?? [] : [],
                misspelled
                    ? checker.guesses(forWordRange: range, in: text, language: language)
                        ?? [] : [],
                misspelled
            )
        }
        try Task.checkCancellation()
        let replacementInfo = ["originalWord": word, "contextBefore": text]
        var items = [AutocompleteSuggestion(text: word, type: .regular,
            source: "servareWord", additionalInfo: replacementInfo)]
        var seen: Set<String> = [word]

        for raw in guesses + matches + completions {
            if items.count == 3 { break }
            var choice = raw
            if word == word.uppercased(), word != word.lowercased() {
                choice = raw.uppercased(with: locale)
            } else if !Prefs.autoCaps,
                word == word.lowercased()
            {
                choice = raw.lowercased(with: locale)
            }
            guard seen.insert(choice).inserted else { continue }
            let corrects = misspelled && raw == guesses.first && items.count == 1
                && SuggestedWordReplacement.allowsAutomaticCorrection(choice)
            items.append(
                AutocompleteSuggestion(text: choice, type: corrects ? .autocorrect : .regular,
                    source: "servareWord", additionalInfo: replacementInfo))
        }

        return AutocompleteResult(inputText: text, suggestions: items)
    }
}
struct SuggestedWordReplacement {
    static func allowsAutomaticCorrection(_ replacement: String) -> Bool {
        // only replace with a hyphenated word when it's tapped
        !replacement.unicodeScalars.contains {
            $0.properties.generalCategory == .dashPunctuation || $0.value == 0x00AD
        }
    }

    static func wordSuffix(_ after: String) -> String {
        String(after.prefix { $0.isLetter || $0.isNumber || $0 == "'" || $0 == "’" })
    }
}

enum KeyboardCorrectionHistory {
    private struct Correction: Codable {
        let original: String
        let replacement: String
        let prefix: String
    }

    private static let key = "keyboardCorrectionHistory"

    private static var entries: [Correction] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Correction].self, from: data)) ?? []
    }

    static func record(original: String, replacement: String, prefix: String) {
        guard original != replacement else { return }
        var records = entries
        let context = String(prefix.suffix(32))
        records.removeAll { $0.replacement == replacement && $0.prefix == context }
        records.append(Correction(original: original, replacement: replacement, prefix: context))
        if let data = try? JSONEncoder().encode(Array(records.suffix(100))) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func original(for word: String, prefix: String, highlighted: Bool = false) -> String? {
        let records = entries
        if let match = records.last(where: {
            $0.replacement == word && $0.prefix == String(prefix.suffix(32))
        }) {
            return match.original
        }
        // a selected word can match even if its surrounding text changed
        return highlighted ? records.last(where: { $0.replacement == word })?.original : nil
    }
}

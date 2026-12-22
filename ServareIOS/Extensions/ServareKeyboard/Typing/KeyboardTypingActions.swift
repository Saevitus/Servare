import KeyboardKit
import ServāreCore
import UIKit

final class TypingActions: StandardKeyboardActionHandler {
    private var correctedOnKey = false
    private var manualCase: Keyboard.KeyboardCase = .lowercased
    var onInput: (() -> Void)?
    var onClipboard: (() -> Void)?
    var search: SuggestionState?

    override func action(for gesture: Keyboard.Gesture, on action: KeyboardAction) -> KeyboardAction
        .GestureAction?
    {
        if let search = search, search.isSearching {
            switch action {
            case .character(let text) where gesture == .release,
                .text(let text) where gesture == .release:
                return { _ in search.append(text) }
            case .space where gesture == .release:
                return { _ in search.append(" ") }
            case .backspace where gesture == .press || gesture == .repeatPress:
                return { _ in search.backspace() }
            case .primary where gesture == .release:
                return { [weak self] _ in
                    if search.clipboardSearch {
                        search.clipboardSearch = false
                        search.clipboardOpen = true
                    } else {
                        search.emojiSearch = false
                        self?.keyboardController?.setKeyboardType(.emojis)
                    }
                }
            case .character, .text, .space, .backspace, .primary:
                return { _ in }
            default:
                break
            }
        }
        if action == .custom(named: "servareEmoji"), gesture == .release {
            return { [weak self] _ in
                self?.search?.emojiSearch = false
                self?.search?.clipboardSearch = false
                self?.keyboardController?.setKeyboardType(.emojis)
            }
        }
        if action == .custom(named: "servareClipboard"), gesture == .release {
            return { [weak self] _ in self?.onClipboard?() }
        }
        return super.action(for: gesture, on: action)
    }

    func resetCase() {
        manualCase = .lowercased
    }

    func restoreCase() {
        guard !Prefs.autoCaps else { return }
        if keyboardContext.keyboardCase != manualCase {
            keyboardContext.keyboardCase = manualCase
        }
    }

    override func handle(_ gesture: Keyboard.Gesture, on action: KeyboardAction) {
        if !KeyboardCharacterPreview.usesKeyboardKitPopup, case .character(let character) = action {
            if gesture == .press, Prefs.keyPreview {
                search?.previewedCharacter = character
            } else if search?.previewedCharacter == character {
                search?.previewedCharacter = nil
            }
        }
        if search?.isSearching == true {
            switch action {
            case .character, .text, .space, .backspace, .primary:
                // skip the default handler so search stays out of the host app
                tryTriggerFeedback(for: gesture, on: action)
                self.action(for: gesture, on: action)?(keyboardController)
                tryChangeKeyboardCase(after: gesture, on: action)
                return
            default:
                break
            }
        }
        restoreCase()
        correctedOnKey = false
        super.handle(gesture, on: action)
        if correctedOnKey, case .character = action {
            let proxy = keyboardContext.textDocumentProxy
            if proxy.documentContextAfterInput?.first?.isWhitespace != true {
                proxy.insertText(" ")
            }
        }
        if !Prefs.autoCaps {
            manualCase = keyboardContext.keyboardCase
        }
        if gesture == .release || gesture == .repeatPress {
            onInput?()
        }
    }

    override func tryApplyAutocorrectSuggestion(
        before gesture: Keyboard.Gesture, on action: KeyboardAction
    ) {
        guard shouldApplyAutocorrectSuggestion(before: gesture, on: action),
            let suggestion = autocompleteContext.suggestionsFromService.first(where: { $0.type == .autocorrect }),
            SuggestedWordReplacement.allowsAutomaticCorrection(suggestion.text)
        else { return }
        correctedOnKey = applyWordSuggestion(suggestion, appendSpace: false)
        // remove an existing space before the key inserts its own
        let proxy = keyboardContext.textDocumentProxy
        if correctedOnKey, action == .space, proxy.documentContextAfterInput?.hasPrefix(" ") == true {
            proxy.adjustTextPosition(byCharacterOffset: 1)
            proxy.deleteBackward()
        }
    }

    @discardableResult
    private func applyWordSuggestion(_ suggestion: AutocompleteSuggestion, appendSpace: Bool) -> Bool {
        let proxy = keyboardContext.textDocumentProxy
        let suffix = suggestion.additionalInfo["wordSuffix"] ?? ""
        let selectedWord = suggestion.additionalInfo["selectedWord"]
        let selection = proxy.selectedText
        guard suggestion.source == "servareWord",
            let original = suggestion.additionalInfo["originalWord"],
            let before = suggestion.additionalInfo["contextBefore"],
            selectedWord.map({ selection == $0 }) ?? (selection?.isEmpty != false),
            proxy.documentContextBeforeInput == before,
            suggestion.additionalInfo["contextAfter"].map({ $0 == (proxy.documentContextAfterInput ?? "") }) ?? true
        else {
            onInput?()
            return false
        }
        let throughWord = before + suffix
        guard selectedWord != nil || (!original.isEmpty && throughWord.hasSuffix(original)) else {
            onInput?()
            return false
        }
        // move past the rest of the word so backspace can replace it
        if !suffix.isEmpty {
            proxy.adjustTextPosition(byCharacterOffset: suffix.count)
            guard proxy.documentContextBeforeInput == throughWord else {
                onInput?()
                return false
            }
        }
        let prefix = selectedWord != nil ? before : String(throughWord.dropLast(original.count))
        if selectedWord == nil {
            for _ in original { proxy.deleteBackward() }
        }
        proxy.insertText(suggestion.text)
        if suggestion.additionalInfo["restoreOriginal"] != "true" {
            KeyboardCorrectionHistory.record(original: original, replacement: suggestion.text, prefix: prefix)
        }
        if appendSpace {
            if proxy.documentContextAfterInput?.hasPrefix(" ") == true {
                proxy.adjustTextPosition(byCharacterOffset: 1)
            } else if proxy.documentContextAfterInput?.first?.isWhitespace != true {
                proxy.insertText(" ")
            }
        }
        autocompleteContext.suggestionsFromService = []
        onInput?()
        return true
    }

    override func handle(_ suggestion: AutocompleteSuggestion) {
        if suggestion.source == "servareWord" {
            applyWordSuggestion(suggestion, appendSpace: true)
            return
        }
        if suggestion.source == "math", let expression = suggestion.additionalInfo["expression"],
            keyboardContext.textDocumentProxy.documentContextBeforeInput?.hasSuffix(expression)
                == true
        {
            for _ in expression { keyboardController?.deleteBackward() }
            keyboardController?.insertText(suggestion.text)
            onInput?()
            return
        }
        super.handle(suggestion)
        onInput?()
    }
}

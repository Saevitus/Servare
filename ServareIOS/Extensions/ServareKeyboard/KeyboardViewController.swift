import KeyboardKit
import ServāreCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

class KeyboardViewController: KeyboardInputViewController {

    private var isActive = false
    private var poller: Timer?
    private var capture: Task<Void, Never>?
    private let heartbeat = KeyboardActivityHeartbeat()
    private var lastSavedCount: Int?
    private var typing: TypingActions?
    private var lookup: Task<Void, Never>?
    private let completer = WordSuggestions()
    private let input = SuggestionState()

    override func viewDidLoad() {
        super.viewDidLoad()

        applyPrefs()
        services.autocompleteService = completer
        services.keyboardBehavior = TypingBehavior(keyboardContext: state.keyboardContext)
        let handler = TypingActions(controller: self)
        typing = handler
        handler.search = input
        handler.onInput = { [weak self] in
            self?.performAutocomplete()
        }
        handler.onClipboard = { [weak self] in
            self?.input.emojiSearch = false
            self?.input.clipboardSearch = false
            self?.input.clipboardOpen = true
        }
        services.actionHandler = handler
    }

    override func viewWillSetupKeyboardView() {
        let suggestions = input
        setupKeyboardView { [weak self] controller in
            TypingKeyboard(
                keyboard: controller.state.keyboardContext,
                input: suggestions,
                services: controller.services,
                insertEmoji: { emoji in
                    controller.originalTextDocumentProxy.insertText(emoji.char)
                },
                dictionaryChanged: { [weak self] in self?.performAutocomplete() }
            )
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        applyPrefs()
        typing?.resetCase()
        typing?.restoreCase()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isActive = true

        applyPrefs()
        performAutocomplete()

        if let root = SharedContainer.groupURL { heartbeat.start(root: root) }
        poller?.invalidate()
        poller = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) {
            [weak self] _ in
            self?.pollPasteboard()
        }

        pollPasteboard()
    }

    override func viewWillDisappear(_ animated: Bool) {
        isActive = false
        lookup?.cancel()
        poller?.invalidate()
        poller = nil
        heartbeat.stop()
        super.viewWillDisappear(animated)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        state.autocompleteContext.suggestionsFromService = []
        state.autocompleteContext.isLoading = false
        input.suggestions = []
        input.hasText = false
        input.previewedCharacter = nil
    }

    override func viewWillSetupInitialKeyboardCase() {
        applyPrefs()
        super.viewWillSetupInitialKeyboardCase()
        if !Prefs.autoCaps {
            typing?.resetCase()
            state.keyboardContext.keyboardCase = .lowercased
        }
    }

    override func performKeyboardContextSync() {
        super.performKeyboardContextSync()
        applyPrefs()
        typing?.restoreCase()
    }

    override func textDidChangeAsync(_ textInput: UITextInput?) {
        // the host field can disappear before keyboardkit's timer fires
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        guard isActive else { return }
        applyPrefs()
        if Prefs.autoCaps {
            setKeyboardCase(state.keyboardContext.preferredKeyboardCase)
        } else {
            typing?.restoreCase()
        }
        tryHandleKeyboardTypeChange()
        performAutocomplete()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        performAutocomplete()
    }

    override var isAutocompleteEnabled: Bool {
        // fields can disable replacements without disabling suggestions
        Prefs.autocorrect || Prefs.predictions
            || Prefs.math
    }

    override func performAutocomplete() {
        guard isActive else { return }
        lookup?.cancel()
        let proxy = textDocumentProxy
        input.hasText = proxy.hasText
        let ctx = state.autocompleteContext
        let type = state.keyboardContext.keyboardType
        let supported =
            type.isAlphabetic
            || (Prefs.math && type.isNumericOrSymbolic)
        guard !input.isSearching, isAutocompleteEnabled, supported
        else {
            ctx.suggestionsFromService = []
            input.suggestions = []
            ctx.isLoading = false
            return
        }
        let text = proxy.documentContextBeforeInput ?? ""
        let after = proxy.documentContextAfterInput ?? ""
        let selected = proxy.selectedText ?? ""
        let hasSelection = !selected.isEmpty
        let suffix = hasSelection ? "" : SuggestedWordReplacement.wordSuffix(after)
        let selectedWord = selected.trimmingCharacters(in: .whitespacesAndNewlines)
        let lookupText = hasSelection ? selectedWord : text + suffix
        if lookupText.isEmpty || lookupText.last?.isWhitespace == true {
            ctx.suggestionsFromService = []
            input.suggestions = []
            ctx.isLoading = false
            return
        }
        let service = completer
        service.locale = state.keyboardContext.locale
        ctx.isLoading = true
        lookup = Task { @MainActor [weak self] in
            do {
                let res = try await service.autocomplete(lookupText)
                try Task.checkCancellation()
                guard let self, self.isActive else { return }
                let candidates = res.suggestions.filter {
                    !hasSelection || ($0.source == "servareWord" && $0.additionalInfo["originalWord"] == selectedWord)
                }
                var suggestions = candidates.map { suggestion in
                    guard suggestion.source == "servareWord" else { return suggestion }
                    var item = suggestion
                    item.additionalInfo["contextBefore"] = text
                    item.additionalInfo["contextAfter"] = after
                    item.additionalInfo["wordSuffix"] = suffix
                    if hasSelection {
                        item.additionalInfo["selectedWord"] = selected
                        item.type = .regular
                    }
                    return item
                }
                if let word = suggestions.first?.additionalInfo["originalWord"] {
                    let prefix = hasSelection ? text : String(lookupText.dropLast(word.count))
                    if let original = KeyboardCorrectionHistory.original(for: word, prefix: prefix, highlighted: hasSelection),
                       let first = suggestions.first {
                        var restore = first
                        restore.text = original
                        restore.type = .regular
                        restore.additionalInfo["restoreOriginal"] = "true"
                        suggestions = [restore] + suggestions.filter { $0.text != original }.prefix(2).map {
                            var item = $0
                            item.type = .regular
                            return item
                        }
                    }
                }
                ctx.suggestionsFromService = suggestions
                self.input.suggestions = suggestions
                ctx.isLoading = false
                ctx.lastError = nil
            } catch is CancellationError {
            } catch {
                guard let self, self.isActive, !Task.isCancelled else { return }
                ctx.suggestionsFromService = []
                self.input.suggestions = []
                ctx.isLoading = false
                ctx.lastError = error
                SharedLogger.log("[AlphabetKeyboard] Suggestions failed: \(error)")
            }
        }
    }

    private func applyPrefs() {
        let ctx = state.keyboardContext
        let kb = ctx.settings
        let feedback = state.feedbackContext.settings
        let caps = Prefs.autoCaps
        if kb.isAutocapitalizationEnabled != caps {
            kb.isAutocapitalizationEnabled = caps
        }
        // nil hands autocapitalization back to the host
        let override: Keyboard.AutocapitalizationType? = caps ? nil : .some(.none)
        if ctx.autocapitalizationTypeOverride != override {
            ctx.autocapitalizationTypeOverride = override
        }
        let enabled = isAutocompleteEnabled
        let correct =
            isActive && Prefs.autocorrect && textDocumentProxy.autocorrectionType != .no
        let ac = state.autocompleteContext.settings
        // avoid publishing unchanged settings on every keystroke
        if ac.isAutocompleteEnabled != enabled {
            ac.isAutocompleteEnabled = enabled
        }
        if ac.isAutocorrectEnabled != correct {
            ac.isAutocorrectEnabled = correct
        }
        // the built-in toolbar reserves space even with empty content
        if ac.isToolbarEnabled {
            ac.isToolbarEnabled = false
        }
        if kb.isPredictiveTextEnabled != enabled {
            kb.isPredictiveTextEnabled = enabled
        }
        let showsCharacterPreview = KeyboardCharacterPreview.usesKeyboardKitPopup && Prefs.keyPreview
        if kb.isCharacterPreviewEnabled != showsCharacterPreview {
            kb.isCharacterPreviewEnabled = showsCharacterPreview
        }
        if kb.isCapsLockShortcutEnabled != Prefs.capsLock {
            kb.isCapsLockShortcutEnabled = Prefs.capsLock
        }
        if kb.isPeriodShortcutEnabled != Prefs.periodShortcut {
            kb.isPeriodShortcutEnabled = Prefs.periodShortcut
        }
        if feedback.isHapticFeedbackEnabled
            != Prefs.haptics
        {
            feedback.isHapticFeedbackEnabled =
                Prefs.haptics
        }
        if feedback.isAudioFeedbackEnabled != Prefs.sound
        {
            feedback.isAudioFeedbackEnabled = Prefs.sound
        }
    }

    override func insertText(_ text: String) {
        let proxy = textDocumentProxy
        let before = proxy.documentContextBeforeInput ?? ""
        guard Prefs.smartPunctuation,
            proxy.keyboardType != .emailAddress,
            proxy.keyboardType != .URL,
            proxy.keyboardType != .asciiCapable
        else {
            super.insertText(text)
            return
        }
        var insertion = text
        if proxy.smartQuotesType != .no, text == "\"" || text == "'" {
            let opensQuote =
                before.isEmpty
                || before.last.map { $0.isWhitespace || "([{—–".contains($0) } == true
            insertion = text == "\"" ? (opensQuote ? "“" : "”") : (opensQuote ? "‘" : "’")
        } else if proxy.smartDashesType != .no, text == "-", before.hasSuffix("-") {
            proxy.deleteBackward()
            insertion = "—"
        } else if Self.shouldDeleteSpaceBeforePunctuation(
            text, before: before, selectedText: proxy.selectedText)
        {
            proxy.deleteBackward()
        }
        super.insertText(insertion)
    }

    private static let attachedPunctuation = Set(".,!?:;…)]}")

    static func shouldDeleteSpaceBeforePunctuation(
        _ text: String, before: String, selectedText: String?
    ) -> Bool {
        guard selectedText?.isEmpty != false,
            text.count == 1,
            let punctuation = text.first,
            attachedPunctuation.contains(punctuation),
            before.hasSuffix(" ")
        else { return false }

        let trailingWord = before.dropLast().reversed().prefix { $0.isLetter || $0.isNumber }
        return trailingWord.contains { $0.isLetter }
    }

    private func pollPasteboard() {
        guard isActive, hasFullAccess, capture == nil else { return }
        let board = UIPasteboard.general
        let count = board.changeCount
        guard count != lastSavedCount, !ClipboardCaptureRecord.contains(count),
            let root = SharedContainer.groupURL else { return }

        let providers = board.itemProviders
        let containsMedia = providers.contains { provider in
            provider.registeredTypeIdentifiers.contains { identifier in
                guard let type = UTType(identifier) else { return false }
                return type.conforms(to: .image) || type.conforms(to: .movie)
                    || type.conforms(to: .audio) || type.conforms(to: .fileURL)
                    || type.conforms(to: .pdf) || type.conforms(to: .archive)
            }
        }
        let text = containsMedia ? nil : board.string
        guard text != nil || !providers.isEmpty else { return }
        let limits = ClipboardLimits(
            defaults: UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard)
        capture = Task { [self] in
            defer { capture = nil }
            do {
                if let text {
                    try await saveClipboardItem(.text(text), count: count, root: root, limits: limits)
                } else {
                    for provider in providers {
                        let item = try await ClipboardItemLoader.load(
                            provider, limit: limits.mediaBytes)
                        try await saveClipboardItem(item, count: count, root: root, limits: limits)
                    }
                }
                ClipboardCaptureRecord.markSaved(count)
                lastSavedCount = count
            } catch {
                SharedLogger.log("Keyboard capture failed: \(error)")
            }
        }
    }

    private func saveClipboardItem(
        _ item: ClipboardImportItem, count: Int, root: URL, limits: ClipboardLimits
    ) async throws {
        try await Task.detached {
            let db = try ClipboardStore(
                dbPath: root.appendingPathComponent("saevit.sqlite").path)
            try ClipboardHistory.saveImported(
                item, changeCount: Int64(count), to: db,
                policy: .keepExisting, limits: limits)
        }.value
    }

}

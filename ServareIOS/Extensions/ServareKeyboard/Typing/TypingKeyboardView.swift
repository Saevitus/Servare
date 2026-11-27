import KeyboardKit
import ServāreCore
import SwiftUI
import UIKit

struct TypingKeyboard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayed: [AutocompleteSuggestion] = []
    @ObservedObject var keyboard: KeyboardContext
    let input: SuggestionState
    let services: KeyboardServices
    let insertEmoji: (Emoji) -> Void
    let dictionaryChanged: () -> Void

    @AppStorage("kbPredictiveText", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var predictive = true
    @AppStorage("kbMathResults", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var math = true

    private var visible: [AutocompleteSuggestion] {
        input.suggestions.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var showRow: Bool {
        let hasMath = math && visible.contains { $0.source == "math" }
        guard !input.clipboardOpen, !input.isSearching,
            input.hasText
        else { return false }

        return (predictive && (keyboard.keyboardType.isAlphabetic
            || keyboard.keyboardType.isNumericOrSymbolic)) || hasMath
    }

    private var layout: KeyboardLayout {
        var layout = KeyboardLayout.standard(for: keyboard)
        guard layout.itemRows.joined().contains(where: { $0.action == .space }) else {
            return layout
        }
        // keep an emoji key even when the system adds an input-mode button
        for row in layout.itemRows.indices {
            layout.itemRows[row].removeAll { $0.action == .keyboardType(.emojis) }
        }
        layout.itemRows.insert(
            layout.createIdealItem(for: .custom(named: "servareEmoji"), width: .input),
            before: .space)
        layout.itemRows.insert(
            layout.createIdealItem(for: .custom(named: "servareClipboard"), width: .input),
            before: .space)
        return layout
    }

    private var suggestionDivider: some View {
        Rectangle()
            .fill(Color.keyboardButtonForeground.opacity(0.1))
            .frame(width: 1, height: 24)
            .accessibilityHidden(true)
    }

    private var emojiHeader: some View {
        HStack(spacing: 8) {
            Button {
                input.emojiSearch = true
                services.actionHandler.handle(.keyboardType(.alphabetic))
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    Text(
                        input.emojiText.isEmpty
                            ? "Search emoji" : input.emojiText
                    )
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 15))
                .foregroundStyle(Color.keyboardButtonForeground.opacity(0.7))
                .padding(.horizontal, 22)
                .frame(height: 34)
                .background(
                    Color.keyboardButtonForeground.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search emoji")
            .accessibilityValue(input.emojiText)
            if !input.emojiText.isEmpty {
                Button {
                    input.emojiText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 30, height: 34)
                }
                .accessibilityLabel("Clear emoji search")
            }
            if input.emojiSearch {
                Button("Cancel") {
                    input.emojiSearch = false
                    input.emojiText = ""
                    services.actionHandler.handle(.keyboardType(.emojis))
                }
                .font(.system(size: 14))
            }
        }
        .foregroundStyle(Color.keyboardButtonForeground)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    private var clipboardHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
            Text(
                input.clipboardText.isEmpty
                    ? "Search clipboard" : input.clipboardText
            )
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                input.clipboardText = ""
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .accessibilityLabel("Clear clipboard search")
            Button("Done") {
                input.clipboardSearch = false
                input.clipboardOpen = true
            }
        }
        .font(.system(size: 15))
        .foregroundStyle(Color.keyboardButtonForeground)
        .padding(12)
    }

    private var emojis: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                if input.emojis.isEmpty {
                    Text(
                        input.emojiText.isEmpty
                            ? "Type to find an emoji" : "No emoji found"
                    )
                    .font(.system(size: 13))
                    .foregroundStyle(Color.keyboardButtonForeground.opacity(0.6))
                    .padding(.horizontal, 8)
                } else {
                    ForEach(input.emojis) { emoji in
                        Button {
                            insertEmoji(emoji)
                        } label: {
                            Text(emoji.char)
                                .font(.system(size: 30))
                                .frame(width: 42, height: 42)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(emoji.unicodeName)
                    }
                }
            }
            .frame(height: 44)
        }
        .scrollIndicators(.hidden)
    }

    private func suggestionSlot(_ suggestion: AutocompleteSuggestion?, verbatim: Bool = false)
        -> some View
    {
        Button {
            if let suggestion {
                services.actionHandler.handle(suggestion)
            }
        } label: {
            Text(
                suggestion.map { verbatim && $0.source != "math" ? "“\($0.text)”" : $0.text } ?? ""
            )
            .underline(
                suggestion?.type == .autocorrect,
                color: Color.keyboardButtonForeground.opacity(0.2))
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Color.keyboardButtonForeground.opacity(0.6))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(SuggestionButtonStyle())
        .contextMenu {
            if let suggestion, suggestion.source != "math",
                suggestion.text.contains(where: { $0.isLetter })
            {
                if services.autocompleteService.hasLearnedWord(suggestion.text) {
                    Button("Remove from Dictionary", systemImage: "book.closed", role: .destructive)
                    {
                        services.autocompleteService.unlearnWord(suggestion.text)
                        dictionaryChanged()
                    }
                } else {
                    Button("Add to Dictionary", systemImage: "text.badge.plus") {
                        services.autocompleteService.learnWord(suggestion.text)
                        dictionaryChanged()
                    }
                }
            }
        }
        .disabled(suggestion == nil)
        .accessibilityLabel(suggestion.map { "Use suggestion \($0.text)" } ?? "")
        .accessibilityHidden(suggestion == nil)
    }

    var body: some View {
        VStack(spacing: 0) {
            if input.emojiSearch {
                emojiHeader
                emojis
            }
            if input.clipboardSearch {
                clipboardHeader
            }
            if !input.clipboardOpen {
                // keep the labels until the row finishes collapsing
                HStack(spacing: 0) {
                    suggestionSlot(displayed.first, verbatim: true)
                    suggestionDivider
                    suggestionSlot(displayed.dropFirst().first)
                    suggestionDivider
                    suggestionSlot(displayed.dropFirst(2).first)
                }
                .frame(height: 40)
                .opacity(showRow ? 1 : 0)
                // leave key clearance when the row collapses
                .frame(height: showRow ? 40 : 18, alignment: .top)
                .clipped()
                .allowsHitTesting(showRow)
                .accessibilityHidden(!showRow)
                .animation(
                    reduceMotion ? .easeOut(duration: 0.12) : .easeInOut(duration: 0.35),
                    value: showRow)

            }
            if input.clipboardOpen {
                KeyboardClipboardPanel(
                    searchState: input,
                    beginSearch: {
                        input.clipboardOpen = false
                        input.clipboardSearch = true
                        services.actionHandler.handle(.keyboardType(.alphabetic))
                    },
                    services: services,
                    hasFullAccess: keyboard.hasFullAccess,
                    close: { input.clipboardOpen = false }
                )
                .frame(height: layout.totalHeight + 18)
            } else {
                KeyboardView(
                    layout: layout,
                    services: services,
                    buttonContent: { key in
                        switch key.item.action {
                        case .custom(named: "servareEmoji"):
                            Image(systemName: "face.smiling")
                                .font(.system(size: 21))
                                .accessibilityLabel("Emoji keyboard")
                        case .custom(named: "servareClipboard"):
                            Image(systemName: "clipboard")
                                .font(.system(size: 20))
                                .accessibilityLabel("Clipboard history")
                        default:
                            key.view
                        }
                    },
                    buttonView: { $0.view },
                    collapsedView: { $0.view },
                    emojiKeyboard: { keyboard in
                        VStack(spacing: 0) {
                            emojiHeader
                            keyboard.view
                        }
                    },
                    toolbar: { _ in EmptyView() }
                )
                .autocompleteToolbarStyle(.init(height: 0, padding: 0))
                .transaction { transaction in
                    transaction.animation = nil
                }
            }
        }
        .onChange(of: visible, initial: true) { _, suggestions in
            if !suggestions.isEmpty || showRow {
                displayed = suggestions
            }
        }
    }
}

private struct SuggestionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.keyboardButtonForeground.opacity(configuration.isPressed ? 0.08 : 0))
    }
}

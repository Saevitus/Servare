import KeyboardKit
import QuartzCore
import ServāreCore
import SwiftUI
import UIKit

struct TypingKeyboard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var keyboard: KeyboardContext
    let input: SuggestionState
    let services: KeyboardServices
    let insertEmoji: (Emoji) -> Void
    let dictionaryChanged: () -> Void

    @AppStorage("kbPredictiveText", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var predictive = true
    @AppStorage("kbAnimateSuggestionBar", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var animateSuggestionBar = false
    @AppStorage("kbMathResults", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var math = true

    private var visible: [AutocompleteSuggestion] {
        input.suggestions.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var showSuggestionBar: Bool {
        let type = keyboard.keyboardType
        let hasMath = math && visible.contains { $0.source == "math" }
        return !input.isSearching && input.hasText
            && ((predictive && (type.isAlphabetic || type.isNumericOrSymbolic)) || hasMath)
    }

    private var animateSuggestions: Bool {
        animateSuggestionBar && !reduceMotion
    }

    private var suggestionRow: some View {
        let suggestions = visible
        let row = HStack(spacing: 0) {
            suggestionSlot(suggestions.first, verbatim: true)
            suggestionDivider
            suggestionSlot(suggestions.dropFirst().first)
            suggestionDivider
            suggestionSlot(suggestions.dropFirst(2).first)
        }

        return Group {
            if animateSuggestions {
                SuggestionBarFade(content: row, isVisible: showSuggestionBar && !suggestions.isEmpty)
            } else {
                row.opacity(showSuggestionBar ? 1 : 0)
            }
        }
        .frame(height: 40)
        .allowsHitTesting(showSuggestionBar)
        .accessibilityHidden(!showSuggestionBar)
        .transaction {
            $0.animation = nil
            $0.disablesAnimations = true
        }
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
                suggestionRow
                    .animation(animateSuggestions ? .easeInOut(duration: 0.2) : nil) { row in
                        row.frame(height: showSuggestionBar ? 40 : 18, alignment: .top)
                    }
                    .clipped()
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
                    buttonView: { key in
                        key.view.anchorPreference(key: PreviewKeyBounds.self, value: .bounds) { bounds in
                            guard !KeyboardCharacterPreview.usesKeyboardKitPopup,
                                  case .character(let character) = key.item.action else { return [:] }
                            return [character: bounds]
                        }
                    },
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
                    if !KeyboardCharacterPreview.usesKeyboardKitPopup {
                        transaction.disablesAnimations = true
                    }
                }
            }
        }
        .overlayPreferenceValue(PreviewKeyBounds.self) { anchors in
            GeometryReader { geometry in
                if let character = input.previewedCharacter, let anchor = anchors[character],
                   let position = previewPosition(for: geometry[anchor], in: geometry.size) {
                    Text(verbatim: character)
                        .font(.system(size: 32))
                        .foregroundStyle(Color(uiColor: .label))
                        .frame(width: 44, height: 46)
                        .background(Color(uiColor: .secondarySystemGroupedBackground),
                                    in: RoundedRectangle(cornerRadius: 8))
                        .position(position)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transaction {
                $0.animation = nil
                $0.disablesAnimations = true
            }
        }
    }

    private func previewPosition(for key: CGRect, in size: CGSize) -> CGPoint? {
        guard key.midX.isFinite, key.minY.isFinite,
              size.width.isFinite, size.height.isFinite,
              size.width >= 44, size.height >= 46 else { return nil }
        return CGPoint(x: min(max(key.midX, 22), size.width - 22),
                       y: min(max(key.minY - 23, 23), size.height - 23))
    }
}

private struct PreviewKeyBounds: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { first, _ in first })
    }
}

private struct SuggestionBarFade<Content: View>: UIViewControllerRepresentable {
    let content: Content
    let isVisible: Bool

    func makeUIViewController(context: Context) -> UIHostingController<Content> {
        let controller = UIHostingController(rootView: content)
        controller.view.backgroundColor = .clear
        controller.view.layer.opacity = isVisible ? 1 : 0
        return controller
    }

    func updateUIViewController(_ controller: UIHostingController<Content>, context: Context) {
        if isVisible { controller.rootView = content }
        let layer = controller.view.layer
        let opacity: Float = isVisible ? 1 : 0
        guard layer.opacity != opacity else { return }

        let from = layer.presentation()?.opacity ?? layer.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = opacity
        CATransaction.commit()

        // animate the layer's opacity outside the swiftui layout pass
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = opacity
        fade.duration = 0.2
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(fade, forKey: "opacity")
    }
}

private struct SuggestionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.keyboardButtonForeground.opacity(configuration.isPressed ? 0.08 : 0))
    }
}

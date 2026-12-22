import ServāreCore
import SwiftUI

struct KeyboardSettingsView: View {
    @Environment(\.appPalette) private var palette
    @AppStorage("kbAutoCapitalization", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var kbAutoCapitalization: Bool = true

    @AppStorage("kbAutoCorrection", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var kbAutoCorrection: Bool = true

    @AppStorage("kbSmartPunctuation", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var kbSmartPunctuation: Bool = true

    @AppStorage("kbCharacterPreview", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var kbCharacterPreview = true
    @AppStorage("kbHapticFeedback", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var kbHapticFeedback = false
    @AppStorage("kbSound", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var kbSound = false
    @AppStorage("kbPredictiveText", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var kbPredictiveText = true
    @AppStorage("kbAnimateSuggestionBar", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var kbAnimateSuggestionBar = false
    @AppStorage("kbCheckSpelling", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var kbCheckSpelling = true
    @AppStorage("kbCapsLock", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var kbCapsLock = true
    @AppStorage("kbPeriodShortcut", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var kbPeriodShortcut = true
    @AppStorage("kbMathResults", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var kbMathResults = true

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            Form {
                Section(header: Text("Feedback").foregroundStyle(palette.secondary)) {
                    Toggle("Character Preview", isOn: $kbCharacterPreview)
                    Toggle("Haptic Feedback", isOn: $kbHapticFeedback)
                    Toggle("Sound", isOn: $kbSound)
                }
                .listRowBackground(palette.card)
                Section(
                    header: Text("Typing Behavior").foregroundStyle(palette.secondary),
                    footer: Text(
                        "These settings apply to Servāre’s keyboard. Predictive Text shows suggestions; Auto-Correction replaces words. Check Spelling adds suggestions without underlining text in other apps."
                    ).foregroundStyle(palette.secondary)
                ) {
                    Toggle("Auto-Capitalization", isOn: $kbAutoCapitalization)
                    Toggle("Auto-Correction", isOn: $kbAutoCorrection)
                    Toggle("Predictive Text", isOn: $kbPredictiveText)
                    Toggle("Animate Suggestion Bar", isOn: $kbAnimateSuggestionBar)
                    Toggle("Check Spelling", isOn: $kbCheckSpelling)
                    Toggle("Show Math Results", isOn: $kbMathResults)
                    Toggle("Enable Caps Lock", isOn: $kbCapsLock)
                    Toggle("Smart Punctuation", isOn: $kbSmartPunctuation)
                    Toggle("\".\" Shortcut", isOn: $kbPeriodShortcut)
                }
                .listRowBackground(palette.card)
                Section {
                    Text(
                        "Show Math Results supports basic arithmetic with +, −, ×, ÷ and parentheses. Double-tap Shift for Caps Lock, or Space to insert a period followed by a space."
                    )
                    Text(
                        "Apple's inline predictions, slide-to-type and system dictation aren't supplied by this custom keyboard. Dictation remains controlled in iOS Settings."
                    )
                }
                .listRowBackground(palette.card)
                .font(.footnote)
                .foregroundStyle(palette.secondary)
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Keyboard Settings")
        .foregroundStyle(palette.primary)
        .toolbarBackground(palette.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

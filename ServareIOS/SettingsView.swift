import ServāreCore
import SwiftUI

struct SettingsView: View {
    @Environment(\.appPalette) private var palette
    @AppStorage("dbEntryLimit", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var dbEntryLimit: Int = 50

    @AppStorage("maxMediaSizeMB", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var maxMediaSizeMB: Int = 50

    @AppStorage("pruneTimeSpanDays", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var pruneTimeSpanDays: Int = 0

    @AppStorage("enableTextFormatting", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var enableTextFormatting: Bool = false

    @AppStorage("enableTextEditing", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var enableTextEditing: Bool = false

    @AppStorage(
        "enableCopyNotifications", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var enableCopyNotifications: Bool = true

    @AppStorage(
        "enableInteractiveCopyNotifications",
        store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var enableInteractiveCopyNotifications = false

    @AppStorage(
        "enableShortcutNotifications", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var enableShortcutNotifications = false

    @AppStorage("appTheme", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var selectedTheme = AppTheme.servare.rawValue

    let store: ClipboardStore?
    @Binding var onPruneRequested: Bool
    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $selectedTheme) {
                        ForEach(AppTheme.allCases) { theme in
                            Text(theme.name).tag(theme.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(palette.primary)
                    .foregroundStyle(palette.primary)
                    .id(palette.primary)
                    HStack(spacing: 12) {
                        Text("Palette")
                        Spacer()
                        ForEach([palette.background, palette.primary, palette.accent].indices, id: \.self) { index in
                            Circle()
                                .fill([palette.background, palette.primary, palette.accent][index])
                                .frame(width: 22, height: 22)
                                .overlay(Circle().stroke(palette.secondary.opacity(0.4), lineWidth: 1))
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Background, text, and accent colour preview")
                    if selectedTheme == AppTheme.custom.rawValue {
                        CustomThemeColorField(title: "Background", key: "customThemeBackground", fallback: "FAF4E5")
                        CustomThemeColorField(title: "Font Colour", key: "customThemeForeground", fallback: "435155")
                        CustomThemeColorField(title: "Accent", key: "customThemeAccent", fallback: "CB4B16")
                    }
                }
                .listRowBackground(palette.card)
                Section {
                    NavigationLink(destination: KeyboardSettingsView()) {
                        Text("Keyboard Settings")
                    }
                    NavigationLink(destination: DictionarySettingsView()) {
                        Label("Dictionary", systemImage: "book.closed")
                    }
                }
                .listRowBackground(palette.card)

                Section(
                    header: Text("Database Limits").foregroundStyle(palette.secondary),
                    footer: Text("Changes will actively prune older history immediately.")
                        .foregroundStyle(
                            palette.secondary)
                ) {
                    Picker("Max Entries", selection: $dbEntryLimit) {
                        Text("10").tag(10)
                        Text("50").tag(50)
                        Text("100").tag(100)
                        Text("500").tag(500)
                        Text("Unlimited").tag(0)
                    }
                    .pickerStyle(.menu)
                    .tint(palette.primary)
                    .foregroundStyle(palette.primary)
                    .id(palette.primary)

                    Picker("Auto-Prune History", selection: $pruneTimeSpanDays) {
                        Text("Never").tag(0)
                        Text("1 Day").tag(1)
                        Text("7 Days").tag(7)
                        Text("30 Days").tag(30)
                    }
                    .pickerStyle(.menu)
                    .tint(palette.primary)
                    .foregroundStyle(palette.primary)
                    .id(palette.primary)
                }
                .listRowBackground(palette.card)

                .onChange(of: dbEntryLimit) { _, _ in triggerPrune() }
                .onChange(of: pruneTimeSpanDays) { _, _ in triggerPrune() }

                Section {
                    Toggle("Copy Notifications", isOn: $enableCopyNotifications)
                    Toggle(
                        "Drag / Tap to Save Notifications",
                        isOn: $enableInteractiveCopyNotifications
                    )
                    .disabled(!enableCopyNotifications)
                    Toggle("Shortcut Action Notifications", isOn: $enableShortcutNotifications)
                } header: {
                    Text("Notifications").foregroundStyle(palette.secondary)
                } footer: {
                    Text(
                        "Copy notifications appear outside the keyboard. Drag / Tap to Save uses an expanded notification. Shortcut notifications show save results. For automations, leave notification filters empty: Get Pending Clipboard Event → If true → Get Clipboard → Save Item to Servāre. The pending check consumes each event once, preventing notification loops. Copy again to retry a failed save."
                    )
                    .foregroundStyle(palette.secondary)
                }
                .listRowBackground(palette.card)

                Section(
                    header: Text("Media Constraints").foregroundStyle(palette.secondary)
                ) {
                    Picker("Max Copied File Size", selection: $maxMediaSizeMB) {
                        Text("10 MB").tag(10)
                        Text("50 MB").tag(50)
                        Text("100 MB").tag(100)
                        Text("500 MB").tag(500)
                    }
                    .pickerStyle(.menu)
                    .tint(palette.primary)
                    .foregroundStyle(palette.primary)
                    .id(palette.primary)
                }
                .listRowBackground(palette.card)

                Section(
                    header: Text("Advanced Features").foregroundStyle(palette.secondary)
                ) {
                    Toggle("Text Formatting Options", isOn: $enableTextFormatting)
                    Toggle("Text Editor Options", isOn: $enableTextEditing)
                }
                .listRowBackground(palette.card)

                Section(header: Text("Debugging").foregroundStyle(palette.secondary)) {
                    NavigationLink("View Debug Logs", destination: LogsView())
                }
                .listRowBackground(palette.card)
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Settings")
        }
        .foregroundStyle(palette.primary)
        .toolbarBackground(palette.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private func triggerPrune() {
        if let store = store {
            let limits = ClipboardLimits(
                defaults: UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard)
            do { try limits.prune(store) } catch {
                SharedLogger.log("Could not prune clipboard history: \(error)")
            }
            onPruneRequested.toggle()
        }
    }
}

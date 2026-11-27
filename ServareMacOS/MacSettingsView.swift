import SwiftUI

struct MacSettingsView: View {
    let model: MacClipboardModel

    var body: some View {
        TabView {
            GeneralClipboardSettings(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }
            ClipboardKeybindSettings(keybinds: model.keybinds)
                .tabItem { Label("Keybinds", systemImage: "keyboard") }
        }
        .frame(width: 520, height: 560)
    }
}

private struct GeneralClipboardSettings: View {
    let model: MacClipboardModel
    @AppStorage("dbEntryLimit") private var entryLimit = 50
    @AppStorage("pruneTimeSpanDays") private var maxAgeDays = 0
    @AppStorage("maxMediaSizeMB") private var maxMediaSizeMB = 50
    @AppStorage("enableTextFormatting") private var enableTextFormatting = false
    @AppStorage("enableTextEditing") private var enableTextEditing = false
    @AppStorage("manualClipboardSaveEnabled") private var manualClipboardSaveEnabled = false
    @AppStorage("clipboardSoundEnabled") private var clipboardSoundEnabled = false
    @AppStorage("clipboardSoundName") private var clipboardSoundName = "Snip"
    @AppStorage("selectionSoundEnabled") private var selectionSoundEnabled = false
    @AppStorage("selectionSoundName") private var selectionSoundName = "Select"
    @State private var showClearConfirmation = false

    private var mediaSize: Binding<Int> {
        Binding(get: { maxMediaSizeMB }, set: { maxMediaSizeMB = min(max($0, 1), 500) })
    }

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Capture") {
                Toggle("Pause automatic capture", isOn: $model.isPaused)
                    .keyboardShortcut(model.keybinds.shortcut(for: .pause))
                Toggle("Enable manual clipboard saving", isOn: $manualClipboardSaveEnabled)
                if manualClipboardSaveEnabled {
                    Button("Save Clipboard Now") { model.capture() }
                        .keyboardShortcut(model.keybinds.shortcut(for: .save))
                    Text("Saves the current clipboard on demand, including while automatic capture is paused.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("History") {
                Picker("History limit", selection: $entryLimit) {
                    Text("10 items").tag(10)
                    Text("50 items").tag(50)
                    Text("100 items").tag(100)
                    Text("500 items").tag(500)
                    Text("Unlimited").tag(0)
                }
                Picker("Keep history for", selection: $maxAgeDays) {
                    Text("Forever").tag(0)
                    Text("1 day").tag(1)
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                }
            }
            Section("Media") {
                HStack {
                    Text("Maximum media size")
                    Spacer()
                    TextField("MB", value: mediaSize, format: .number.grouping(.never))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 70)
                        .accessibilityLabel("Maximum media size in megabytes")
                    Text("MB").foregroundStyle(.secondary)
                    Stepper("Maximum media size", value: mediaSize, in: 1...500)
                        .labelsHidden()
                }
                Text("Enter a value from 1 to 500 MB.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Sounds — Clipboard Capture") {
                Toggle("Play a sound when an item is saved", isOn: $clipboardSoundEnabled)
                HStack {
                    Picker("Clipboard sound", selection: $clipboardSoundName) {
                        Text("Snip").tag("Snip")
                        Text("Paper").tag("Paper")
                    }
                    Button("Preview") { model.previewClipboardSound() }
                }
                Text("Plays when the clipboard is captured. Selecting a saved item uses the separate sound below.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Sounds — Item Selection") {
                Toggle("Play a sound when selecting an item", isOn: $selectionSoundEnabled)
                HStack {
                    Picker("Selection sound", selection: $selectionSoundName) {
                        Text("Soft Tap").tag("Select")
                        Text("Knock").tag("Knock")
                    }
                    Button("Preview") { model.previewSelectionSound() }
                }
                Text("Plays when you copy a saved item from the dropdown, including with a keyboard shortcut.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Advanced Features") {
                Toggle("Text Formatting Options", isOn: $enableTextFormatting)
                Toggle("Text Editor Options", isOn: $enableTextEditing)
            }
            Section("Clipboard") {
                HStack {
                    Button("Clear Clipboard") { model.clearClipboard() }
                    Spacer()
                    Button("Clear History…", role: .destructive) { showClearConfirmation = true }
                        .keyboardShortcut(model.keybinds.shortcut(for: .clear))
                        .disabled(model.entries.isEmpty)
                }
                Text("Clear Clipboard empties the current system clipboard. Clear History removes all saved items.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Allow clipboard access in System Settings when macOS asks so Servāre can save copied items.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .onAppear {
            if selectionSoundName == "Soft Knock" { selectionSoundName = "Select" }
            if clipboardSoundName == "Knock" {
                selectionSoundName = "Knock"
                selectionSoundEnabled = clipboardSoundEnabled
            }
            if !["Snip", "Paper"].contains(clipboardSoundName) {
                clipboardSoundName = "Snip"
            }
        }
        .onChange(of: entryLimit) { model.refresh() }
        .onChange(of: maxAgeDays) { model.refresh() }
        .confirmationDialog("Clear all saved clipboard history?", isPresented: $showClearConfirmation) {
            Button("Clear History", role: .destructive) { model.clearHistory() }
        }
        .alert("Servāre", isPresented: Binding(get: { model.errorMessage != nil },
                                              set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

private struct ClipboardKeybindSettings: View {
    @Bindable var keybinds: MacKeybinds

    var body: some View {
        Form {
            Section {
                Picker("Action modifiers", selection: $keybinds.actionModifiers) {
                    Text("⌘⌥ Command–Option").tag("commandOption")
                    Text("⌘⇧ Command–Shift").tag("commandShift")
                    Text("⌃⌥ Control–Option").tag("controlOption")
                }
                ForEach(ClipboardShortcutAction.allCases) { action in
                    HStack {
                        Text(action.title)
                        Spacer()
                        TextField("Key", text: Binding(get: { keybinds.key(for: action) },
                                                     set: { keybinds.setKey($0, for: action) }))
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.center)
                            .frame(width: 50)
                            .accessibilityLabel("\(action.title) shortcut key")
                    }
                }
                if keybinds.hasDuplicates {
                    Text("Choose different letters for each action. Conflicting shortcuts are disabled.")
                        .font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("Actions")
            } footer: {
                Text("Item shortcuts work in the clipboard menu. Capture and clear shortcuts work in Settings; manual saving must be enabled. Enter one letter per action, or leave it blank to disable.")
            }
            Section("Quick Copy") {
                Toggle("Enable shortcuts for the first 9 items", isOn: $keybinds.quickCopyEnabled)
                Picker("Quick copy modifier", selection: $keybinds.quickCopyModifiers) {
                    Text("⌘ Command").tag("command")
                    Text("⌥ Option").tag("option")
                    Text("⌃ Control").tag("control")
                }
                .disabled(!keybinds.quickCopyEnabled)
            }
            Section("Navigation") {
                LabeledContent("Move through items", value: "↑ / ↓")
                LabeledContent("Copy selected item", value: "Return")
                LabeledContent("Settings", value: "⌘ ,")
                LabeledContent("Quit", value: "⌘ Q")
            }
            Button("Restore Default Keybinds") { keybinds.reset() }
        }
        .formStyle(.grouped)
    }
}

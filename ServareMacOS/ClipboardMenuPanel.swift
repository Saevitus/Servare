import AppKit
import SwiftUI

struct ClipboardMenuPanel: View {
    let model: MacClipboardModel
    @State private var searchText = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredID: Int64?
    @State private var keyboardScrollID: Int64?
    @State private var hoveredRowID: Int64?
    @State private var previewID: Int64?
    @State private var isPreviewHovered = false
    @State private var editingEntry: ClipboardEntry?
    @FocusState private var searchFocused: Bool

    private var filteredEntries: [ClipboardEntry] {
        model.entries.filter {
            searchText.isEmpty || model.title(for: $0).localizedCaseInsensitiveContains(searchText)
        }
    }

    private var previewEntry: ClipboardEntry? {
        filteredEntries.first { $0.id == previewID }
    }

    private func copyAndDismiss(_ entry: ClipboardEntry) {
        if model.copy(entry) { dismiss() }
    }

    var body: some View {
        @Bindable var model = model
        let entries = filteredEntries
        let quickCopyNumbers = Dictionary(
            uniqueKeysWithValues: entries.prefix(9).enumerated().map {
                ($0.element.id, $0.offset + 1)
            })
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("Servāre").font(.headline)
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search clipboard…", text: $searchText)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onSubmit {
                            if let entry = filteredEntries.first(where: { $0.id == hoveredID })
                                ?? filteredEntries.first
                            {
                                copyAndDismiss(entry)
                            }
                        }
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(12)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(entries) { entry in
                                ClipboardMenuRow(
                                    entry: entry, mediaURL: model.media(for: entry),
                                    isPinned: model.pinnedIDs.contains(entry.id),
                                    isHighlighted: hoveredID == entry.id,
                                    shortcut: quickCopyNumbers[entry.id], keybinds: model.keybinds
                                ) {
                                    copyAndDismiss(entry)
                                }
                                .id(entry.id)
                                .onHover { isHovering in
                                    if isHovering {
                                        hoveredRowID = entry.id
                                        hoveredID = entry.id
                                    } else if hoveredRowID == entry.id {
                                        hoveredRowID = nil
                                    }
                                }
                                .contextMenu {
                                    ClipboardActions(entry: entry, model: model) {
                                        editingEntry = entry
                                    }
                                }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: keyboardScrollID) {
                        if let keyboardScrollID { proxy.scrollTo(keyboardScrollID) }
                    }
                }
                .overlay {
                    if filteredEntries.isEmpty {
                        ContentUnavailableView(
                            searchText.isEmpty ? "No Clipboard Items" : "No Results",
                            systemImage: "clipboard",
                            description: Text(
                                searchText.isEmpty
                                    ? "Copy something to save it here."
                                    : "Try a different search."))
                    }
                }
                Divider()
                HStack(spacing: 0) {
                    Button("Settings…") {
                        openSettings()
                        NSApplication.shared.activate()
                    }
                    .keyboardShortcut(",")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(model.status.isEmpty ? "\(model.entries.count) items" : model.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                    Button("Quit") { NSApplication.shared.terminate(nil) }
                        .keyboardShortcut("q")
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .buttonStyle(.borderless)
                .padding(12)
            }
            .frame(width: 400)
        }
        .frame(height: 540)
        .background(.regularMaterial)
        .background {
            ClipboardPreviewWindow(entry: previewEntry, model: model, reduceMotion: reduceMotion) {
                isPreviewHovered = $0
            }
        }
        .onDisappear {
            hoveredRowID = nil
            previewID = nil
            isPreviewHovered = false
        }
        .onAppear {
            searchFocused = true
            hoveredRowID = nil
            previewID = nil
            isPreviewHovered = false
        }
        .onChange(of: searchText) {
            hoveredID = nil
            hoveredRowID = nil
            previewID = nil
        }
        .task(id: hoveredRowID) {
            guard let id = hoveredRowID else { return }
            do { try await Task.sleep(for: .milliseconds(140)) } catch { return }
            guard hoveredRowID == id else { return }
            previewID = id
        }
        .task(id: hoveredRowID == nil && !isPreviewHovered) {
            guard hoveredRowID == nil && !isPreviewHovered else { return }
            // wait for the pointer to cross the gap between windows
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            previewID = nil
        }
        .onMoveCommand { direction in
            let entries = filteredEntries
            guard !entries.isEmpty else { return }
            let current = entries.firstIndex { $0.id == hoveredID } ?? -1
            if direction == .down { hoveredID = entries[min(current + 1, entries.count - 1)].id }
            if direction == .up { hoveredID = entries[max(current - 1, 0)].id }
            if direction == .down || direction == .up { keyboardScrollID = hoveredID }
        }
        .sheet(item: $editingEntry) { entry in
            ClipboardTextEditor(entry: entry, model: model)
        }
        .alert(
            "Servāre",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

}

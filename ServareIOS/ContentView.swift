import ServāreCore
import SwiftUI
import UIKit
import Vision

struct ContentView: View {
    @Environment(\.appPalette) private var palette
    let store: ClipboardStore
    @State private var monitor: ClipboardMonitor?

    @State private var entries: [ClipboardEntry] = []
    @State private var pinnedIDs: Set<Int64> = []
    @State private var searchText: String = ""

    @State private var showCopyNotification: Bool = false
    @State private var copyToastTask: Task<Void, Never>?
    @State private var isSelectionMode: Bool = false
    @State private var selectedIds: Set<Int64> = []
    @State private var refreshToggle: Bool = false
    @State private var previewEntry: ClipboardEntry? = nil

    @AppStorage("enableTextFormatting", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var enableTextFormatting: Bool = false

    @AppStorage("enableTextEditing", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var enableTextEditing: Bool = false

    var filteredEntries: [ClipboardEntry] {
        if searchText.isEmpty {
            return entries
        } else {
            return entries.filter { $0.content.localizedCaseInsensitiveContains(searchText) }
        }
    }

    private var mediaDirectoryURL: URL? {
        SharedContainer.groupURL?.appendingPathComponent("Media")
    }

    private func parseEntry(_ content: String) -> EntryType {
        guard let directory = mediaDirectoryURL,
            let url = ClipboardMediaStore(directory: directory).url(for: content)
        else { return .text(content) }
        return ClipboardVisualMedia.kind(for: url) == .image || content.hasPrefix("[MEDIA:IMAGE]")
            ? .image(url.lastPathComponent, url) : .file(url.lastPathComponent, url)
    }

    var body: some View {
        NavigationView {
            ZStack {
                palette.background.ignoresSafeArea()

                List(filteredEntries, id: \.id) { entry in
                    ClipboardHistoryRow(
                        entry: entry, parsed: parseEntry(entry.content),
                        isPinned: pinnedIDs.contains(entry.id),
                        onTogglePin: { togglePin(entry) },
                        isSelectionMode: isSelectionMode,
                        isSelected: selectedIds.contains(entry.id),
                        enableTextFormatting: enableTextFormatting,
                        enableTextEditing: enableTextEditing,
                        onSelect: { toggleSelection(for: entry.id) },
                        onPreview: { previewEntry = entry },
                        onDelete: { deleteSingleEntry(entry.id) },
                        onExtractText: extractTextFromImage,
                        onCopy: { copyToClipboard($0, rawContent: $1, originalId: $2) }
                    )
                    .listRowBackground(palette.background)
                }
                .listStyle(PlainListStyle())
                .scrollContentBackground(.hidden)
                .searchable(
                    text: $searchText, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Search clipboard...")

                if showCopyNotification {
                    VStack {
                        Spacer()
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(palette.accent)
                            Text("Copied to clipboard")
                                .font(.subheadline)
                        }
                        .padding()
                        .background(palette.card)
                        .cornerRadius(20)
                        .shadow(radius: 5)
                        .padding(.bottom, 20)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(1)
                }
            }
            .sheet(item: $previewEntry) { entry in
                ClipboardEntryPreview(
                    entry: entry,
                    entryType: parseEntry(entry.content),
                    onSave: { newContent in
                        do {
                            try ClipboardHistory.replace(
                                entry.id, with: newContent, changeCount: 0, in: store)

                            try loadEntries()
                        } catch {
                            SharedLogger.log("Failed to edit entry: \(error)")
                        }
                    }
                )
            }
            .foregroundStyle(palette.primary)
        .toolbarBackground(palette.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: -2) {
                        Text("Servāre")
                            .font(.system(size: 26, weight: .heavy, design: .default))
                            .foregroundStyle(palette.primary)

                        Text("clipboard")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(
                                palette.secondary
                            )
                            .textCase(.lowercase)
                    }
                }

                if isSelectionMode {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Cancel") {
                            withAnimation {
                                isSelectionMode = false
                                selectedIds.removeAll()
                            }
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        HStack {
                            Button("Select All") {
                                if selectedIds.count == filteredEntries.count {
                                    selectedIds.removeAll()
                                } else {
                                    selectedIds = Set(filteredEntries.map { $0.id })
                                }
                            }
                            Button(role: .destructive, action: deleteSelected) {
                                Image(systemName: "trash")
                            }
                            .disabled(selectedIds.isEmpty)
                            .foregroundStyle(selectedIds.isEmpty ? Color.gray : Color.red)
                        }
                    }
                } else {
                    ToolbarItem(placement: .navigationBarLeading) {
                        NavigationLink(
                            destination: SettingsView(
                                store: store, onPruneRequested: $refreshToggle)
                        ) {
                            Image(systemName: "gear")
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Select") {
                            withAnimation {
                                isSelectionMode = true
                            }
                        }
                    }
                }
            }
            .onAppear {
                if monitor == nil {
                    monitor = ClipboardMonitor(store: store, historyChanged: reloadHistory)
                }
                monitor?.captureClipboard()
                reloadHistory()
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.didBecomeActiveNotification)
            ) { _ in
                monitor?.captureClipboard()
                reloadHistory()
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: Notification.Name("ServareShortcutHistoryChanged"))
            ) {
                _ in
                reloadHistory()
            }
            .onChange(of: refreshToggle) { _, _ in
                reloadHistory()
            }
            .onDisappear { copyToastTask?.cancel() }
        }
    }

    private func copyToClipboard(
        _ parsed: EntryType, rawContent: String? = nil, originalId: Int64? = nil
    ) {
        switch parsed {
        case .text(let text):
            UIPasteboard.general.string = text
        case .image(_, let url), .file(_, let url):
            guard FileManager.default.fileExists(atPath: url.path) else {
                SharedLogger.log("Could not copy missing media: \(url.lastPathComponent)")
                return
            }
            do {
                try ClipboardMediaCopy.copy(url)
            } catch {
                SharedLogger.log("Could not copy media: \(error)")
                return
            }

        }

        monitor?.didCopySavedItem()

        if let id = originalId, let content = rawContent {
            do {
                try ClipboardHistory.replace(
                    id, with: content,
                    changeCount: Int64(UIPasteboard.general.changeCount), in: store)
            } catch {
                SharedLogger.log("Could not move entry \(id) to top: \(error)")
            }
        } else if originalId == nil, let textToSave = UIPasteboard.general.string {
            do {
                try ClipboardHistory.save(
                    textToSave,
                    changeCount: Int64(UIPasteboard.general.changeCount), to: store,
                    policy: .keepNormalized,
                    limits: ClipboardLimits(
                        defaults: UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard))
            } catch { SharedLogger.log("Could not save copied text: \(error)") }
        }

        reloadHistory()

        showCopyToast()
    }

    private func showCopyToast() {
        copyToastTask?.cancel()
        withAnimation { showCopyNotification = true }
        copyToastTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            withAnimation { showCopyNotification = false }
        }
    }

    private func extractTextFromImage(at url: URL) {
        guard let cgImage = UIImage(contentsOfFile: url.path)?.cgImage else { return }

        let requestHandler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        let request = VNRecognizeTextRequest { request, error in
            guard let observations = request.results as? [VNRecognizedTextObservation], error == nil
            else {
                SharedLogger.log("OCR Error: \(error?.localizedDescription ?? "Unknown error")")
                return
            }

            let extractedText = observations.compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")

            DispatchQueue.main.async {
                UIPasteboard.general.string = extractedText

                do {
                    if !extractedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        try ClipboardHistory.save(
                            extractedText, changeCount: 0, to: self.store,
                            policy: .keepNormalized,
                            limits: ClipboardLimits(
                                defaults: UserDefaults(suiteName: SharedContainer.suiteName)
                                    ?? .standard))
                        try self.loadEntries()
                    }
                } catch {
                    SharedLogger.log("Failed to save extracted text: \(error)")
                }

                showCopyToast()
            }
        }

        request.recognitionLevel = .accurate

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try requestHandler.perform([request])
            } catch {
                SharedLogger.log("Failed to perform OCR: \(error)")
            }
        }
    }

    private func deleteSingleEntry(_ id: Int64) {
        do {
            try ClipboardHistory.delete([id], from: store)
            try loadEntries()
        } catch {
            SharedLogger.log("Failed to delete entry: \(error)")
        }
    }

    private func toggleSelection(for id: Int64) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
    }

    private func deleteSelected() {
        do {
            try ClipboardHistory.delete(Array(selectedIds), from: store)
            withAnimation {
                selectedIds.removeAll()
                isSelectionMode = false
            }
            try loadEntries()
        } catch {
            SharedLogger.log("Failed to delete entries: \(error)")
        }
    }

    private func togglePin(_ entry: ClipboardEntry) {
        do {
            try ClipboardHistory.setPinned(!pinnedIDs.contains(entry.id), content: entry.content)
            reloadHistory()
        } catch { SharedLogger.log("Could not change pin: \(error)") }
    }

    private func reloadHistory() {
        do {
            try ClipboardLimits(
                defaults: UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard
            ).prune(store)
            try loadEntries()
        } catch {
            SharedLogger.log("Failed to get entries: \(error)")
        }
    }

    private func loadEntries() throws {
        (entries, pinnedIDs) = try ClipboardHistory.orderedEntries(store.getEntries())
    }
}

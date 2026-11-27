import ImageIO
import KeyboardKit
import ServāreCore
import SwiftUI
import UIKit

struct KeyboardClipboardPanel: View {
    let searchState: SuggestionState
    let beginSearch: () -> Void
    // a faint fill keeps blank space interactive without hiding the material
    private let panelColor = UIColor.white.withAlphaComponent(0.02)
    let services: KeyboardServices
    let hasFullAccess: Bool
    let close: () -> Void

    @State private var entries: [ClipboardEntry] = []
    @State private var pinnedIDs: Set<Int64> = []
    @State private var status: String?
    @State private var scrollToTopRequest = 0

    private var filteredEntries: [ClipboardEntry] {
        let query = searchState.clipboardText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return entries }
        return entries.filter { $0.content.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) {
                    HStack(spacing: 8) {
                        Image(systemName: "keyboard")
                        Text("ABC")
                    }
                    .frame(minWidth: 88, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Return to keyboard")
                Spacer()
                Text(status ?? "Clipboard")
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Spacer()
                Button {
                    scrollToTopRequest += 1
                } label: {
                    Image(systemName: "arrow.up.to.line")
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("Back to top")
                Button(action: loadEntries) {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("Refresh clipboard history")
            }
            .font(.system(size: 14))
            .padding(.horizontal, 12)
            .frame(height: 44)

            HStack(spacing: 8) {
                Button(action: beginSearch) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                        Text(
                            searchState.clipboardText.isEmpty
                                ? "Search clipboard" : searchState.clipboardText
                        )
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if !searchState.clipboardText.isEmpty {
                    Button {
                        searchState.clipboardText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("Clear clipboard search")
                }
            }
            .font(.system(size: 14))
            .foregroundStyle(Color.keyboardButtonForeground.opacity(0.65))
            .padding(.horizontal, 10)
            .background(
                Color.keyboardButtonForeground.opacity(0.08), in: RoundedRectangle(cornerRadius: 9)
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            if filteredEntries.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "clipboard")
                    Text(
                        status == nil
                            ? (entries.isEmpty ? "No saved items" : "No matching items")
                            : "Unable to load history"
                    )
                    .font(.system(size: 14))
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                KeyboardClipboardList(
                    entries: filteredEntries,
                    pinnedIDs: pinnedIDs,
                    foreground: UIColor(Color.keyboardButtonForeground),
                    background: panelColor,
                    scrollID: scrollToTopRequest,
                    content: { entry in
                        guard let url = mediaURL(entry.content) else { return (entry.content, nil) }
                        if entry.content.hasPrefix("[MEDIA:IMAGE]") {
                            return ("Image · Tap to copy", thumbnail(url))
                        }
                        return ("File · Tap to copy", UIImage(systemName: "doc"))
                    },
                    select: paste,
                    pasteText: { text in
                        services.actionHandler.handle(.text(text))
                        close()
                    },
                    historyChanged: loadEntries
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(Color.keyboardButtonForeground)
        .background(Color(uiColor: panelColor))
        .task { loadEntries() }
    }

    private func loadEntries() {
        guard let root = SharedContainer.groupURL else {
            status = "Shared history unavailable"
            return
        }
        do {
            let store = try ClipboardStore(
                dbPath: root.appendingPathComponent("saevit.sqlite").path)
            (entries, pinnedIDs) = try ClipboardHistory.orderedEntries(store.getEntries())
            status = nil
        } catch {
            SharedLogger.log("[KeyboardClipboard] Could not load history: \(error)")
            status = "Couldn’t load history"
        }
    }

    private func mediaURL(_ content: String) -> URL? {
        guard let root = SharedContainer.groupURL else { return nil }
        return ClipboardMediaStore(directory: root.appendingPathComponent("Media")).url(
            for: content)
    }

    private func thumbnail(_ url: URL) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 114,
                ] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
    }

    private func paste(_ entry: ClipboardEntry) {
        guard let url = mediaURL(entry.content) else {
            services.actionHandler.handle(.text(entry.content))
            close()
            return
        }
        guard hasFullAccess else {
            status = "Enable Full Access to copy media"
            return
        }
        do {
            try ClipboardMediaCopy.copy(url)
        } catch {
            SharedLogger.log("[KeyboardClipboard] Could not copy media: \(error)")
            status = "Media unavailable"
            return
        }
        do {
            guard let root = SharedContainer.groupURL else { throw ClipboardImportError.unsupported }
            let store = try ClipboardStore(dbPath: root.appendingPathComponent("saevit.sqlite").path)
            try ClipboardHistory.replace(
                entry.id, with: entry.content,
                changeCount: Int64(UIPasteboard.general.changeCount), in: store)
            loadEntries()
            scrollToTopRequest += 1
        } catch {
            SharedLogger.log("[KeyboardClipboard] Could not move copied media to top: \(error)")
        }
        // media needs the host app’s paste action
        status = "Copied · Hold in chat and paste"
    }
}

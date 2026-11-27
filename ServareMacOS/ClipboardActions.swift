import AppKit
import SwiftUI


struct ClipboardActions: View {
    let entry: ClipboardEntry
    let model: MacClipboardModel
    let onEdit: () -> Void
    @AppStorage("enableTextFormatting") private var enableTextFormatting = false
    @AppStorage("enableTextEditing") private var enableTextEditing = false

    var body: some View {
        Button("Copy") { model.copy(entry) }
        Button {
            model.togglePin(entry)
        } label: {
            Label(model.pinnedIDs.contains(entry.id) ? "Unpin" : "Pin",
                systemImage: model.pinnedIDs.contains(entry.id) ? "pin.slash" : "pin")
        }
        if let url = model.media(for: entry) {
            if entry.content.hasPrefix("[MEDIA:IMAGE]") {
                Button("Extract Text from Image") {
                    Task { await model.extractText(from: url) }
                }
            } else {
                Button("Copy File as Text") {
                    do {
                        model.copyText(try String(contentsOf: url, encoding: .utf8))
                    } catch {
                        model.errorMessage = "This file could not be read as UTF-8 text."
                    }
                }
            }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            ShareLink(item: url)
        } else {
            if enableTextEditing {
                Button("Edit Text…", action: onEdit)
            }
            if enableTextFormatting {
                Divider()
                Menu("Convert Case") {
                    Button("lowercase") { model.copyText(entry.content.lowercased()) }
                    Button("UPPERCASE") { model.copyText(entry.content.uppercased()) }
                    Button("Title Case") { model.copyText(entry.content.capitalized) }
                }
                Button("Copy as Plain Text") { model.copyText(entry.content) }
                Button("Copy Trimmed Text") {
                    model.copyText(entry.content.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
            ShareLink(item: entry.content)
        }
        Divider()
        Button("Delete", role: .destructive) { model.delete([entry.id]) }
    }
}

struct ClipboardTextEditor: View {
    let entry: ClipboardEntry
    let model: MacClipboardModel
    @Environment(\.dismiss) private var dismiss
    @State private var text: String

    init(entry: ClipboardEntry, model: MacClipboardModel) {
        self.entry = entry
        self.model = model
        _text = State(initialValue: entry.content)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Edit Text").font(.headline)
            TextEditor(text: $text).font(.body)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.edit(entry, text: text)
                    dismiss()
                }
                .disabled(text.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding().frame(width: 500, height: 350)
    }
}

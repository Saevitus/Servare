import ServāreCore
import SwiftUI
import UIKit

struct ClipboardEntryPreview: View {
    @Environment(\.appPalette) private var palette
    let entry: ClipboardEntry
    let entryType: EntryType
    let onSave: ((String) -> Void)?
    @Environment(\.dismiss) var dismiss

    @AppStorage("enableTextEditing", store: UserDefaults(suiteName: SharedContainer.suiteName))
    var enableTextEditing: Bool = false

    @State private var isEditing: Bool = false
    @State private var editedText: String = ""
    @State private var fileTextContent: String? = nil

    var isEditable: Bool {
        guard enableTextEditing else { return false }
        if case .text = entryType { return true }
        if case .file = entryType, fileTextContent != nil { return true }
        return false
    }

    var body: some View {
        NavigationView {
            ZStack {
                palette.background.ignoresSafeArea()

                Group {
                    switch entryType {
                    case .text(let text):
                        if isEditing {
                            TextEditor(text: $editedText)
                                .padding()
                                .font(.body)
                        } else {
                            ScrollView {
                                Text(text)
                                    .padding()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    case .image(_, let url):
                        ClipboardMediaPreview(url: url, isContextPreview: false)
                    case .file(_, let url) where ClipboardVisualMedia.kind(for: url) != .other:
                        ClipboardMediaPreview(url: url, isContextPreview: false)
                    case .file(let filename, _):
                        if let text = fileTextContent {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack {
                                    Image(systemName: "doc.text.fill")
                                        .foregroundStyle(palette.accent)
                                    Text(filename)
                                        .font(.headline)
                                    Spacer()
                                }
                                .padding()
                                .background(palette.card)

                                Divider()

                                if isEditing {
                                    TextEditor(text: $editedText)
                                        .padding()
                                        .font(.body)
                                } else {
                                    ScrollView {
                                        Text(text)
                                            .padding()
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                        } else {
                            VStack(spacing: 20) {
                                Image(systemName: "doc.fill")
                                    .font(.system(size: 100))
                                    .foregroundStyle(palette.accent)
                                Text(filename)
                                    .font(.title)
                                    .multilineTextAlignment(.center)
                                    .padding()
                            }
                        }
                    }
                }
                .navigationTitle(isEditable ? "View / Edit" : "View")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        if isEditable {
                            if isEditing {
                                Button("Cancel") {
                                    isEditing = false
                                    if case .text(let text) = entryType {
                                        editedText = text
                                    } else if let text = fileTextContent {
                                        editedText = text
                                    }
                                }
                            } else {
                                Button("Edit") {
                                    isEditing = true
                                }
                            }
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        if isEditing {
                            Button("Save") {
                                if case .file(_, let url) = entryType {
                                    do {
                                        try ClipboardHistory.withStorageLock {
                                            try editedText.write(
                                                to: url, atomically: true, encoding: .utf8)
                                        }
                                    } catch {
                                        SharedLogger.log("Could not save edited file: \(error)")
                                        return
                                    }
                                    onSave?(entry.content)
                                } else {
                                    onSave?(editedText)
                                }
                                dismiss()
                            }
                            .fontWeight(.bold)
                        } else {
                            Button("Done") { dismiss() }
                        }
                    }
                }
            }
            .foregroundStyle(palette.primary)
        .toolbarBackground(palette.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
            .onAppear {
                switch entryType {
                case .text(let text):
                    editedText = text
                case .file(_, let url) where ClipboardVisualMedia.kind(for: url) == .other:
                    if let text = try? String(contentsOf: url, encoding: .utf8) {
                        fileTextContent = text
                        editedText = text
                    }
                default:
                    break
                }
            }
        }
    }
}

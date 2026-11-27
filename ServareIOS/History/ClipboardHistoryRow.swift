import ServāreCore
import SwiftUI
import UIKit
import ImageIO
import UniformTypeIdentifiers
import Photos
import LinkPresentation

struct ClipboardHistoryRow: View {
    @Environment(\.appPalette) private var palette
    @State private var showMediaShare = false
    let entry: ClipboardEntry
    let parsed: EntryType
    let isPinned: Bool
    let onTogglePin: () -> Void
    let isSelectionMode: Bool
    let isSelected: Bool
    let enableTextFormatting: Bool
    let enableTextEditing: Bool
    let onSelect: () -> Void
    let onPreview: () -> Void
    let onDelete: () -> Void
    let onExtractText: (URL) -> Void
    let onCopy: (EntryType, String?, Int64?) -> Void

    var body: some View {
        HStack {
            if isSelectionMode {
                Image(
                    systemName: isSelected
                        ? "checkmark.circle.fill" : "circle"
                )
                .foregroundStyle(isSelected ? palette.accent : palette.secondary)
                .padding(.trailing, 8)
            }

            VStack(alignment: .leading, spacing: 4) {
                switch parsed {
                case .text(let text):
                    Text(text)
                        .lineLimit(3)
                        .font(.body)
                        .foregroundStyle(
                            palette.primary)
                case .image(_, let url):
                    if let image = UIImage(contentsOfFile: url.path) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(height: 100)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .clipped()
                            .cornerRadius(8)
                    } else {
                        Text("Image missing").foregroundStyle(.red).italic()
                    }
                case .file(let filename, let url):
                    if ClipboardVisualMedia.kind(for: url) != .other {
                        ClipboardMediaThumbnail(url: url)
                            .frame(height: 100)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        HStack {
                            Image(systemName: "doc.fill")
                                .foregroundStyle(palette.accent)
                                .font(.largeTitle)
                            Text(filename)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(
                                    palette.primary)
                        }
                    }
                }

                Text(formatDate(entry.timestamp))
                    .font(.caption)
                    .foregroundStyle(
                        palette.secondary)
            }
            Spacer()
            if isPinned { Image(systemName: "pin.fill").foregroundStyle(.secondary) }
        }
        .foregroundStyle(palette.primary)
        .contentShape(Rectangle())
        .padding(.vertical, 12)
        .padding(.horizontal, 16)
        .onTapGesture {
            if isSelectionMode {
                onSelect()
            } else {
                onCopy(parsed, entry.content, entry.id)
            }
        }
        .contextMenu {
            if !isSelectionMode {
                Button(action: onTogglePin) {
                    Label(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash" : "pin")
                }
                Button {
                    onPreview()
                } label: {
                    if enableTextEditing, case .text(_) = parsed {
                        Label("View / Edit", systemImage: "pencil.and.outline")
                    } else {
                        Label("View", systemImage: "eye")
                    }
                }

                Button {
                    onCopy(parsed, entry.content, entry.id)
                } label: {
                    if case .file(_, let url) = parsed,
                        ClipboardVisualMedia.kind(for: url) == .other
                    {
                        Label("Copy as file", systemImage: "doc.on.doc")
                    } else {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                }

                if case .text(let text) = parsed {
                    if enableTextFormatting {
                        Button {
                            onCopy(.text(text.lowercased()), nil, nil)
                        } label: {
                            Label(
                                "Copy as lowercase",
                                systemImage: "textformat.size.smaller")
                        }

                        Button {
                            onCopy(.text(text.uppercased()), nil, nil)
                        } label: {
                            Label(
                                "Copy as uppercase",
                                systemImage: "textformat.size.larger")
                        }

                        Button {
                            onCopy(.text(text.trimmingCharacters(in: .whitespacesAndNewlines)), nil, nil)
                        } label: {
                            Label("Copy no formatting", systemImage: "textformat")
                        }
                    }

                    ShareLink(item: text) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                } else if case .image(_, let url) = parsed {
                    Button {
                        onExtractText(url)
                    } label: {
                        Label("Extract Text", systemImage: "text.viewfinder")
                    }

                    Button { showMediaShare = true } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                } else if case .file(_, let url) = parsed {
                    if ClipboardVisualMedia.kind(for: url) == .other,
                        let text = try? String(contentsOf: url, encoding: .utf8)
                    {
                        Button {
                            onCopy(.text(text), nil, nil)
                        } label: {
                            Label("Copy as text", systemImage: "doc.plaintext")
                        }
                    }
                    Button { showMediaShare = true } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        } preview: {
            switch parsed {
            case .text(let text):
                Text(text)
                    .font(.body)
                    .padding()
                    .lineLimit(15)
                    .truncationMode(.tail)
                    .frame(maxWidth: 300, alignment: .leading)
                    .foregroundStyle(palette.primary)
                    .background(palette.card)
            case .image(_, let url):
                ClipboardMediaPreview(url: url, isContextPreview: true)
                    .frame(width: 320, height: 320)
            case .file(_, let url) where ClipboardVisualMedia.kind(for: url) != .other:
                ClipboardMediaPreview(url: url, isContextPreview: true)
                    .frame(width: 320, height: 240)
            case .file(let filename, _):
                VStack(spacing: 16) {
                    Image(systemName: "doc.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(palette.accent)
                    Text(filename)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .frame(width: 250, height: 200)
            }
        }
        .sheet(isPresented: $showMediaShare) {
            switch parsed {
            case .image(_, let url), .file(_, let url):
                ClipboardMediaShareSheet(url: url)
            case .text: EmptyView()
            }
        }
        .padding(.vertical, 8)
        .listRowBackground(
            RoundedRectangle(cornerRadius: 12)
                .fill(palette.card)
                .padding(.vertical, 4)
                .padding(.horizontal, 16)
        )
        .listRowSeparator(.hidden)
    }

    private func formatDate(_ timestamp: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

private struct ClipboardMediaShareSheet: View {
    let url: URL
    @State private var errorMessage: String?

    var body: some View {
        ClipboardMediaActivityController(url: url) { errorMessage = $0 }
            .alert("Couldn’t Save to Photos", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
    }
}

private struct ClipboardMediaActivityController: UIViewControllerRepresentable {
    let url: URL
    let onError: (String) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let kind = ClipboardVisualMedia.kind(for: url)
        let isVisual = kind != .other
        let save = isVisual ? [ClipboardSaveMediaActivity(url: url, onError: onError)] : []
        let controller = UIActivityViewController(
            activityItems: [ClipboardMediaShareItem(url: url)], applicationActivities: save)
        if isVisual { controller.excludedActivityTypes = [.saveToCameraRoll] }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private final class ClipboardMediaShareItem: NSObject, UIActivityItemSource {
    private let url: URL
    private let type: UTType
    private let image: UIImage?

    init(url: URL) {
        self.url = url
        type = UTType(filenameExtension: url.pathExtension)
            ?? (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? .data
        image = type.conforms(to: .image) ? UIImage(contentsOfFile: url.path) : nil
        super.init()
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        image as Any? ?? url
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?) -> Any? { url }

    func activityViewController(_ activityViewController: UIActivityViewController,
        dataTypeIdentifierForActivityType activityType: UIActivity.ActivityType?) -> String {
        type.identifier
    }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = url.lastPathComponent
        metadata.originalURL = url
        metadata.url = url
        if let image { metadata.imageProvider = NSItemProvider(object: image) }
        return metadata
    }
}

private final class ClipboardSaveMediaActivity: UIActivity {
    private let url: URL
    private let onError: (String) -> Void

    init(url: URL, onError: @escaping (String) -> Void) {
        self.url = url
        self.onError = onError
        super.init()
    }

    override class var activityCategory: UIActivity.Category { .action }
    override var activityType: UIActivity.ActivityType? { UIActivity.ActivityType("us.servare.saveMedia") }
    override var activityTitle: String? {
        switch ClipboardVisualMedia.kind(for: url) {
        case .video: "Save Video"
        case .livePhoto: "Save Live Photo"
        default: "Save Image"
        }
    }
    override var activityImage: UIImage? { UIImage(systemName: "square.and.arrow.down") }
    override func canPerform(withActivityItems activityItems: [Any]) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    override func perform() {
        Task { @MainActor in
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                activityDidFinish(false)
                onError("Allow Servāre to add photos in iOS Settings to save this item.")
                return
            }
            do {
                let kind = ClipboardVisualMedia.kind(for: url)
                let resources: [URL]
                if kind == .livePhoto {
                    resources = try FileManager.default.contentsOfDirectory(at: url,
                        includingPropertiesForKeys: nil).filter { file in
                        let type = UTType(filenameExtension: file.pathExtension)
                        return type?.conforms(to: .image) == true || type?.conforms(to: .movie) == true
                    }
                    guard resources.contains(where: { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }),
                        resources.contains(where: { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .movie) == true })
                    else { throw ClipboardImportError.unsupported }
                } else { resources = [url] }
                try await PHPhotoLibrary.shared().performChanges {
                    let request = PHAssetCreationRequest.forAsset()
                    for resource in resources {
                        let isVideo = UTType(filenameExtension: resource.pathExtension)?.conforms(to: .movie) == true
                        let resourceType: PHAssetResourceType = isVideo ? (kind == .livePhoto ? .pairedVideo : .video) : .photo
                        request.addResource(with: resourceType, fileURL: resource, options: nil)
                    }
                }
                activityDidFinish(true)
            } catch {
                activityDidFinish(false)
                onError(error.localizedDescription)
            }
        }
    }
}

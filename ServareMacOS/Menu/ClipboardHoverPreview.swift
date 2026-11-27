import AppKit
import ImageIO
import UniformTypeIdentifiers
import SwiftUI

struct ClipboardHoverPreview: View {
    let entry: ClipboardEntry?
    let model: MacClipboardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Preview").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let entry {
                    Button {
                        model.copy(entry)
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help("Copy item")
                }
            }
            .padding(12)
            Divider()
            if let entry {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let url = model.media(for: entry) {
                            if entry.content.hasPrefix("[MEDIA:IMAGE]") {
                                MacClipboardImage(url: url, maxPointSize: 540)
                            } else {
                                Image(systemName: "doc.fill").font(.system(size: 48))
                                    .foregroundStyle(.secondary)
                                Text(url.lastPathComponent).textSelection(.enabled)
                            }
                        } else {
                            Text(entry.content).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(14)
                }
                Spacer(minLength: 0)
                Divider()
                ClipboardPreviewMetadata(entry: entry, model: model)
            } else {
                Spacer()
                Text("Hover over an item to preview it")
                    .foregroundStyle(.secondary).padding()
                Spacer()
            }
        }
    }
}

private struct ClipboardPreviewMetadata: View {
    let entry: ClipboardEntry
    let model: MacClipboardModel
    @State private var fileDetails: [(String, String)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let metadata = model.metadata(for: entry) {
                if let app = metadata.application {
                    LabeledContent("Application") {
                        HStack(spacing: 4) {
                            if let identifier = metadata.bundleIdentifier,
                                let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable().frame(width: 14, height: 14)
                            }
                            Text(app)
                        }
                    }
                }
                LabeledContent("First recorded", value: metadata.firstRecorded.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Last copied", value: metadata.lastCopied.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Copies tracked", value: metadata.copies.formatted())
            } else {
                LabeledContent("Saved", value: Date(timeIntervalSince1970: TimeInterval(entry.timestamp)).formatted(date: .abbreviated, time: .shortened))
            }
            if model.media(for: entry) == nil {
                LabeledContent("Type", value: "Text")
                LabeledContent("Size", value: ByteCountFormatter.string(fromByteCount: Int64(entry.content.utf8.count), countStyle: .file))
                LabeledContent("Characters", value: entry.content.count.formatted())
                LabeledContent("Words", value: entry.content.split(whereSeparator: { $0.isWhitespace }).count.formatted())
            } else {
                ForEach(fileDetails, id: \.0) { detail in
                    LabeledContent(detail.0, value: detail.1)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
        .padding(12)
        .task(id: entry.content) {
            fileDetails = []
            guard let url = model.media(for: entry) else { return }
            let details = await Task.detached(priority: .utility) {
                Self.details(for: url)
            }.value
            guard !Task.isCancelled else { return }
            fileDetails = details
        }
    }

    nonisolated private static func details(for url: URL) -> [(String, String)] {
        var result: [(String, String)] = []
        let type = UTType(filenameExtension: url.pathExtension)
        result.append(("Type", type?.localizedDescription ?? (url.pathExtension.isEmpty ? "File" : url.pathExtension.uppercased())))
        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]), let bytes = values.fileSize {
            result.append(("Size", ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)))
        }
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int {
            result.append(("Dimensions", "\(width) × \(height) px"))
            let frames = CGImageSourceGetCount(source)
            if frames > 1 { result.append(("Frames", frames.formatted())) }
        }
        return result
    }
}

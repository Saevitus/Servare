import Foundation
import UniformTypeIdentifiers

#if os(iOS)
    import Photos
    import UIKit
#endif

@MainActor
public enum ClipboardItemLoader {
    public static func load(_ provider: NSItemProvider, limit: Int) async throws
        -> ClipboardImportItem
    {
        #if os(iOS)
            if provider.canLoadObject(ofClass: PHLivePhoto.self) {
                return try await loadLivePhoto(provider, limit: limit)
            }
        #endif
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        // prefer the movie over its poster image or text
        if let type = types.first(where: {
            $0.conforms(to: .movie) || $0.conforms(to: .audio) || $0.conforms(to: .pdf)
                || $0.conforms(to: .archive)
        }) {
            return try await loadFile(provider, type: type, limit: limit)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            return try await loadFileURL(provider, limit: limit)
        }
        if let type = types.first(where: { $0.conforms(to: .image) }) {
            return try await loadFile(provider, type: type, limit: limit)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            return try await loadURL(provider, limit: limit)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            return .text(try await loadText(provider))
        }
        #if os(iOS)
            if let type = types.first(where: { $0 == .rtf || $0 == .html }) {
                let data: Data = try await withCheckedThrowingContinuation { continuation in
                    provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, error in
                        if let data { continuation.resume(returning: data) }
                        else { continuation.resume(throwing: error ?? ClipboardImportError.unsupported) }
                    }
                }
                guard data.count <= limit else { throw ClipboardMediaError.tooLarge }
                let documentType: NSAttributedString.DocumentType = type == .rtf ? .rtf : .html
                return .text(try NSAttributedString(
                    data: data, options: [.documentType: documentType], documentAttributes: nil).string)
            }
        #endif
        if let type = types.first(where: { $0.conforms(to: .data) }),
            type.preferredFilenameExtension != nil {

            return try await loadFile(provider, type: type, limit: limit)
        }
        throw ClipboardImportError.unsupported
    }

    #if os(iOS)
        private static func loadLivePhoto(_ provider: NSItemProvider, limit: Int) async throws
            -> ClipboardImportItem
        {
            let photo: PHLivePhoto = try await withCheckedThrowingContinuation { continuation in
                provider.loadObject(ofClass: PHLivePhoto.self) { photo, error in
                    if let photo = photo as? PHLivePhoto {
                        continuation.resume(returning: photo)
                    } else {
                        continuation.resume(throwing: error ?? ClipboardImportError.unsupported)
                    }
                }
            }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
                UUID().uuidString)
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            var resources: [ClipboardLivePhotoResource] = []
            var size = 0
            for (index, resource) in PHAssetResource.assetResources(for: photo).enumerated() {
                let ext =
                    UTType(resource.uniformTypeIdentifier)?.preferredFilenameExtension ?? "dat"
                let url = directory.appendingPathComponent("resource-\(index)." + ext)
                try await withCheckedThrowingContinuation {
                    (continuation: CheckedContinuation<Void, Error>) in
                    PHAssetResourceManager.default().writeData(
                        for: resource, toFile: url, options: nil
                    ) { error in
                        if let error {
                            continuation.resume(throwing: error)
                        } else {
                            continuation.resume()
                        }
                    }
                }
                let count = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard count <= limit - size else { throw ClipboardMediaError.tooLarge }
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                guard data.count <= limit - size else { throw ClipboardMediaError.tooLarge }
                size += data.count
                resources.append(ClipboardLivePhotoResource(data: data, fileExtension: ext))
            }
            return .livePhoto(resources)
        }
    #endif

    nonisolated private static func readFile(_ url: URL, type: UTType?, limit: Int) throws
        -> ClipboardImportItem
    {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [
            .fileSizeKey, .isDirectoryKey, .contentTypeKey,
        ])
        guard values.isDirectory != true else { throw ClipboardImportError.folder }
        guard (values.fileSize ?? 0) <= limit else { throw ClipboardMediaError.tooLarge }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !data.isEmpty else { throw ClipboardImportError.empty }
        guard data.count <= limit else { throw ClipboardMediaError.tooLarge }
        let resolvedType =
            type ?? values.contentType ?? UTType(filenameExtension: url.pathExtension)
        return .media(
            data,
            fileExtension: resolvedType?.preferredFilenameExtension ?? url.pathExtension,
            isImage: resolvedType?.conforms(to: .image) == true)
    }

    private static func loadFile(
        _ provider: NSItemProvider, type: UTType, limit: Int
    ) async throws -> ClipboardImportItem {
        do {
            return try await withCheckedThrowingContinuation { continuation in
                provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                    guard let url else {
                        continuation.resume(throwing: error ?? ClipboardImportError.unsupported)
                        return
                    }
                    // the provider deletes this file when the callback returns
                    continuation.resume(
                        with: Result { try readFile(url, type: type, limit: limit) })
                }
            }
        } catch let error as ClipboardMediaError {
            throw error
        } catch let error as ClipboardImportError where error != .unsupported {
            throw error
        } catch {
            let data: Data = try await withCheckedThrowingContinuation { continuation in
                provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, error in
                    if let data {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(throwing: error ?? ClipboardImportError.unsupported)
                    }
                }
            }
            guard !data.isEmpty else { throw ClipboardImportError.empty }
            guard data.count <= limit else { throw ClipboardMediaError.tooLarge }
            return .media(
                data, fileExtension: type.preferredFilenameExtension ?? "",
                isImage: type.conforms(to: .image))
        }
    }

    nonisolated private static func urlValue(_ item: NSSecureCoding?) -> URL? {
        if let url = item as? URL { return url }
        if let text = item as? String { return URL(string: text) }
        if let data = item as? Data { return URL(dataRepresentation: data, relativeTo: nil) }
        return nil
    }

    private static func loadFileURL(_ provider: NSItemProvider, limit: Int) async throws
        -> ClipboardImportItem
    {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) {
                item, error in
                guard let url = urlValue(item), url.isFileURL else {
                    continuation.resume(throwing: error ?? ClipboardImportError.unsupported)
                    return
                }
                continuation.resume(with: Result { try readFile(url, type: nil, limit: limit) })
            }
        }
    }

    private static func loadURL(_ provider: NSItemProvider, limit: Int) async throws
        -> ClipboardImportItem
    {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) {
                item, error in
                if let url = urlValue(item) {
                    if url.isFileURL {
                        continuation.resume(
                            with: Result { try readFile(url, type: nil, limit: limit) })
                    } else {
                        continuation.resume(returning: .text(url.absoluteString))
                    }
                } else {
                    continuation.resume(throwing: error ?? ClipboardImportError.unsupported)
                }
            }
        }
    }

    private static func loadText(_ provider: NSItemProvider) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) {
                item, error in
                if let text = item as? String {
                    continuation.resume(returning: text)
                } else if let data = item as? Data,
                    let text = String(data: data, encoding: .utf8)
                        ?? String(data: data, encoding: .utf16)
                {
                    continuation.resume(returning: text)
                } else {
                    continuation.resume(throwing: error ?? ClipboardImportError.unsupported)
                }
            }
        }
    }
}

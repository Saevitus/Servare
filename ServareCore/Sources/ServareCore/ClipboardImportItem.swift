import CryptoKit
import Foundation

nonisolated public enum ClipboardImportError: Error, LocalizedError, Equatable {
    case unsupported
    case empty
    case folder

    public var errorDescription: String? {
        switch self {
        case .unsupported: "This content couldn’t be read. Try sharing the original file or link."
        case .empty: "The item is empty."
        case .folder: "Folders aren’t supported. Share individual files instead."
        }
    }
}

nonisolated public struct ClipboardLivePhotoResource: Sendable {
    public let data: Data
    public let fileExtension: String

    public init(data: Data, fileExtension: String) {
        self.data = data
        self.fileExtension = fileExtension
    }
}

nonisolated public enum ClipboardImportItem: Sendable {
    case text(String)
    case livePhoto([ClipboardLivePhotoResource])
    case media(Data, fileExtension: String, isImage: Bool)

    public func content(in directory: URL, limit: Int, preferredName: String? = nil) throws
        -> String
    {
        switch self {
        case .text(let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ClipboardImportError.empty
            }
            return text
        case .livePhoto(let resources):
            return try saveLivePhoto(
                resources, in: directory, limit: limit, preferredName: preferredName)
        case .media(let data, let fileExtension, let isImage):
            return try ClipboardMediaStore(directory: directory)
                .save(
                    data, extension: fileExtension, isImage: isImage, limit: limit,
                    preferredName: preferredName)
        }
    }
    private func saveLivePhoto(
        _ resources: [ClipboardLivePhotoResource], in directory: URL, limit: Int,
        preferredName: String?
    ) throws -> String {
        guard resources.count >= 2 else { throw ClipboardImportError.unsupported }
        var size = 0
        var hash = SHA256()
        for resource in resources {
            guard !resource.data.isEmpty else { throw ClipboardImportError.empty }
            guard resource.data.count <= limit - size else { throw ClipboardMediaError.tooLarge }
            size += resource.data.count
            hash.update(data: resource.data)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        let base = ClipboardMediaStore.preferredBaseName(preferredName, fallback: digest)
        var name = base + ".pvt"
        var suffix = 2
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) {
            let existing = directory.appendingPathComponent(name)
            let identical = resources.enumerated().allSatisfy { index, resource in
                let ext = ClipboardMediaStore.sanitizedExtension(resource.fileExtension)
                return
                    (try? Data(
                        contentsOf: existing.appendingPathComponent("resource-\(index)." + ext),
                        options: .mappedIfSafe)) == resource.data
            }
            if identical { break }
            name = "\(base) (\(suffix)).pvt"
            suffix += 1
        }
        let destination = directory.appendingPathComponent(name, isDirectory: true)
        if !FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            let staging = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: staging) }
            for (index, resource) in resources.enumerated() {
                let ext = ClipboardMediaStore.sanitizedExtension(resource.fileExtension)
                try resource.data.write(
                    to: staging.appendingPathComponent("resource-\(index)." + ext), options: .atomic
                )
            }
            do {
                try FileManager.default.moveItem(at: staging, to: destination)
            } catch {
                guard FileManager.default.fileExists(atPath: destination.path) else { throw error }
            }
        }
        return "[MEDIA:FILE]" + name
    }

}

extension ClipboardHistory {
    @discardableResult
    public static func saveImported(
        _ item: ClipboardImportItem, preferredName: String? = nil,
        changeCount: Int64, to store: ClipboardStore, policy: DuplicatePolicy,
        limits: ClipboardLimits
    ) throws -> Bool {
        try withStorageLock {
            let content = try item.content(
                in: mediaDirectory, limit: limits.mediaBytes, preferredName: preferredName)
            return try save(
                content, changeCount: changeCount, to: store, policy: policy, limits: limits)
        }
    }
}

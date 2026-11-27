import CryptoKit
import Darwin
import Foundation

extension ClipboardEntry: Identifiable {}

nonisolated public struct ClipboardLimits {
    public let entryCount: UInt32
    public let maxAgeSeconds: UInt64
    public let mediaBytes: Int

    public init(defaults: UserDefaults) {
        entryCount = UInt32(clamping: max(0, defaults.object(forKey: "dbEntryLimit") as? Int ?? 50))
        let days = max(0, defaults.integer(forKey: "pruneTimeSpanDays"))
        maxAgeSeconds = UInt64(clamping: min(days, Int.max / 86_400)) * 86_400
        let megabytes = max(1, defaults.object(forKey: "maxMediaSizeMB") as? Int ?? 50)
        mediaBytes = megabytes > Int.max / 1_048_576 ? Int.max : megabytes * 1_048_576
    }

    public func prune(_ store: ClipboardStore) throws {
        try ClipboardHistory.prune(store, limits: self)
    }
}

nonisolated public enum ClipboardMediaError: Error, LocalizedError {
    case tooLarge
    case empty

    public var errorDescription: String? {
        switch self {
        case .tooLarge: "This item exceeds the maximum media size in Settings."
        case .empty: "The media item is empty."
        }
    }
}

nonisolated public struct ClipboardMediaStore {
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    public func save(
        _ data: Data, extension fileExtension: String, isImage: Bool, limit: Int,
        preferredName: String? = nil
    ) throws -> String {
        try ClipboardHistory.withStorageLock(directory: directory) {
            try saveLocked(
                data, extension: fileExtension, isImage: isImage, limit: limit,
                preferredName: preferredName)
        }
    }

    private func saveLocked(
        _ data: Data, extension fileExtension: String, isImage: Bool, limit: Int,
        preferredName: String?
    ) throws -> String {
        guard !data.isEmpty else { throw ClipboardMediaError.empty }
        guard data.count <= limit else { throw ClipboardMediaError.tooLarge }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let ext = Self.sanitizedExtension(fileExtension)
        let base = Self.preferredBaseName(preferredName, fallback: hash)
        let ending = ext.isEmpty ? "" : "." + ext
        var filename = base + ending
        var suffix = 2
        while FileManager.default.fileExists(
            atPath: directory.appendingPathComponent(filename).path)
        {
            let existing = directory.appendingPathComponent(filename)
            if let source = InputStream(url: existing), Self.matches(source, hash: hash) { break }
            filename = "\(base) (\(suffix))" + ending
            suffix += 1
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(filename)
        if !FileManager.default.fileExists(atPath: destination.path) {
            try data.write(to: destination, options: .atomic)
        }
        return (isImage ? "[MEDIA:IMAGE]" : "[MEDIA:FILE]") + filename
    }

    static func sanitizedExtension(_ fileExtension: String) -> String {
        String(fileExtension.filter { $0.isLetter || $0.isNumber }.prefix(16))
    }

    static func preferredBaseName(_ preferredName: String?, fallback: String) -> String {
        let cleaned = String(
            (preferredName ?? "").unicodeScalars.filter {
                !CharacterSet.controlCharacters.contains($0) && !"/\\:".unicodeScalars.contains($0)
            }
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty || cleaned == "." || cleaned == ".."
            ? fallback : String(cleaned.prefix(120))
    }

    private static func matches(_ stream: InputStream, hash: String) -> Bool {
        stream.open()
        defer { stream.close() }
        var digest = SHA256()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count >= 0 else { return false }
            if count == 0 { break }
            digest.update(data: Data(buffer.prefix(count)))
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined() == hash
    }

    public func url(for content: String) -> URL? {
        guard let prefix = ["[MEDIA:IMAGE]", "[MEDIA:FILE]"].first(where: content.hasPrefix) else {
            return nil
        }
        let filename = String(content.dropFirst(prefix.count))
        guard !filename.isEmpty, filename != ".", filename != "..",
            filename == (filename as NSString).lastPathComponent
        else { return nil }
        return directory.appendingPathComponent(filename)
    }
}

nonisolated public enum ClipboardHistory {
    public enum DuplicatePolicy {
        case keepExisting
        case moveToTop
        case keepNormalized
    }

    @discardableResult
    public static func save(
        _ text: String, changeCount: Int64, to store: ClipboardStore,
        policy: DuplicatePolicy, limits: ClipboardLimits, directory: URL = mediaDirectory
    ) throws -> Bool {
        try withStorageLock(directory: directory) {
            let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let previous = try store.getEntries()
            let duplicate = previous.first { entry in
                switch policy {
                case .keepExisting, .moveToTop: entry.content == text
                case .keepNormalized:
                    entry.content.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        == normalized
                }
            }
            let added: Bool
            switch policy {
            case .keepExisting, .keepNormalized:
                added =
                    duplicate == nil
                    ? try store.addEntry(text: text, changeCount: changeCount) : false
            case .moveToTop:
                added = try store.replaceEntry(
                    text: text, changeCount: changeCount, previousId: duplicate?.id)
            }
            try pruneLocked(store, limits: limits, directory: directory)
            try removeUnreferencedMedia(previous, from: store, directory: directory)
            return added
        }
    }

    private final class StorageLock: @unchecked Sendable {
        let lock = NSRecursiveLock()
        var depth = 0
    }
    private static let storageLock = StorageLock()

    public static var mediaDirectory: URL {
        #if os(iOS)
            let root =
                SharedContainer.groupURL
                ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        #else
            let root = FileManager.default.urls(
                for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Saev-it", isDirectory: true)
        #endif
        return root.appendingPathComponent("Media", isDirectory: true)
    }

    public static func withStorageLock<Result>(
        directory: URL = mediaDirectory, _ operation: () throws -> Result
    ) throws -> Result {
        storageLock.lock.lock()
        defer { storageLock.lock.unlock() }
        if storageLock.depth > 0 { return try operation() }
        let root = directory.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let descriptor = root.appendingPathComponent("history.lock").path.withCString {
            Darwin.open($0, O_CREAT | O_RDWR, mode_t(0o600))
        }
        guard descriptor >= 0 else { throw POSIXError(.EIO) }
        defer { Darwin.close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw POSIXError(.EIO) }
        defer { flock(descriptor, LOCK_UN) }
        storageLock.depth += 1
        defer { storageLock.depth -= 1 }
        return try operation()
    }

    private static func pinKey(_ content: String) -> String {
        SHA256.hash(data: Data(content.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func pinKeys(in directory: URL) throws -> Set<String> {
        let url = directory.deletingLastPathComponent().appendingPathComponent("pinned_items.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode(Set<String>.self, from: Data(contentsOf: url))
    }

    private static func writePins(_ keys: Set<String>, in directory: URL) throws {
        let root = directory.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(keys).write(
            to: root.appendingPathComponent("pinned_items.json"), options: .atomic)
    }

    public static func setPinned(_ pinned: Bool, content: String, directory: URL = mediaDirectory) throws {
        try withStorageLock(directory: directory) {
            var keys = try pinKeys(in: directory)
            if pinned { keys.insert(pinKey(content)) }
            else { keys.remove(pinKey(content)) }
            try writePins(keys, in: directory)
        }
    }

    private static func pinnedIDs(in entries: [ClipboardEntry], directory: URL) throws -> Set<Int64> {
        try withStorageLock(directory: directory) {
            let keys = try pinKeys(in: directory)
            return Set(entries.filter { keys.contains(pinKey($0.content)) }.map(\.id))
        }
    }

    public static func orderedEntries(
        _ entries: [ClipboardEntry], directory: URL = mediaDirectory
    ) throws -> (entries: [ClipboardEntry], pinnedIDs: Set<Int64>) {
        let pinned = try pinnedIDs(in: entries, directory: directory)
        let ordered = entries.sorted {
            if pinned.contains($0.id) != pinned.contains($1.id) { return pinned.contains($0.id) }
            if $0.timestamp != $1.timestamp { return $0.timestamp > $1.timestamp }
            return $0.id > $1.id
        }
        return (ordered, pinned)
    }

    public static func replace(
        _ id: Int64, with content: String, changeCount: Int64, in store: ClipboardStore,
        directory: URL = mediaDirectory
    ) throws {
        try withStorageLock(directory: directory) {
            let previous = try store.getEntries()
            _ = try store.replaceEntry(text: content, changeCount: changeCount, previousId: id)
            if let old = previous.first(where: { $0.id == id }), old.content != content {
                var keys = try pinKeys(in: directory)
                if keys.remove(pinKey(old.content)) != nil {
                    keys.insert(pinKey(content))
                    try writePins(keys, in: directory)
                }
            }
            try removeUnreferencedMedia(previous, from: store, directory: directory)
        }
    }

    public static func delete(
        _ ids: [Int64], from store: ClipboardStore, directory: URL = mediaDirectory
    ) throws {
        try withStorageLock(directory: directory) {
            let previous = try store.getEntries().filter { ids.contains($0.id) }
            try store.deleteEntries(ids: ids)
            var keys = try pinKeys(in: directory)
            for entry in previous { keys.remove(pinKey(entry.content)) }
            try writePins(keys, in: directory)
            try removeUnreferencedMedia(previous, from: store, directory: directory)
        }
    }

    public static func prune(
        _ store: ClipboardStore, limits: ClipboardLimits, directory: URL = mediaDirectory
    ) throws {
        try withStorageLock(directory: directory) {
            try pruneLocked(store, limits: limits, directory: directory)
        }
    }

    private static func pruneLocked(
        _ store: ClipboardStore, limits: ClipboardLimits, directory: URL
    ) throws {
        let previous = try store.getEntries()
        let pinned = try pinnedIDs(in: previous, directory: directory)
        if pinned.isEmpty {
            try store.prune(limit: limits.entryCount, maxAgeSecs: limits.maxAgeSeconds)
        } else {
            let cutoff = Date().timeIntervalSince1970 - Double(limits.maxAgeSeconds)
            var kept = 0
            let removed = previous.filter { entry in
                guard !pinned.contains(entry.id) else { return false }
                if limits.maxAgeSeconds > 0, Double(entry.timestamp) < cutoff { return true }
                kept += 1
                return limits.entryCount > 0 && kept > Int(limits.entryCount)
            }
            if !removed.isEmpty { try store.deleteEntries(ids: removed.map(\.id)) }
        }
        try removeUnreferencedMedia(previous, from: store, directory: directory)
    }

    private static func removeUnreferencedMedia(
        _ previous: [ClipboardEntry], from store: ClipboardStore, directory: URL
    ) throws {
        let media = ClipboardMediaStore(directory: directory)
        let survivors = Set(try store.getEntries().compactMap { media.url(for: $0.content) })
        let removed = Set(previous.compactMap { media.url(for: $0.content) }).subtracting(survivors)
        for url in removed where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}

import AppIntents
import Foundation
import UniformTypeIdentifiers

#if os(iOS)
    import ServāreCore
#endif

actor ShortcutClipboardStore {
    static let shared = ShortcutClipboardStore()
    private func rootURL() throws -> URL {
        #if os(iOS)
            if let group = SharedContainer.groupURL { return group }
            return try FileManager.default.url(
                for: .documentDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true)
        #else
            return try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            )
            .appendingPathComponent("Saev-it", isDirectory: true)
        #endif
    }

    private var preferences: UserDefaults {
        #if os(iOS)
            return UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard
        #else
            return .standard
        #endif
    }

    private func openStore() throws -> ClipboardStore {
        let root = try rootURL()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return try ClipboardStore(dbPath: root.appendingPathComponent("saevit.sqlite").path)
    }

    private func didChange() throws {
        let revision = try rootURL().appendingPathComponent("shortcuts_revision")
        try Data(UUID().uuidString.utf8).write(to: revision, options: .atomic)
        Task { @MainActor in
            NotificationCenter.default.post(
                name: Notification.Name("ServareShortcutHistoryChanged"), object: nil)
        }
    }

    @discardableResult
    func saveText(_ text: String, changeCount: Int64 = -1) throws -> Bool {
        guard !text.isEmpty else { throw ServareShortcutError.emptyInput }
        let store = try openStore()
        let added = try ClipboardHistory.save(
            text, changeCount: changeCount,
            to: store, policy: .keepExisting, limits: ClipboardLimits(defaults: preferences))
        try didChange()
        return added
    }

    @discardableResult
    func saveData(_ data: Data, filename: String, type: UTType?, changeCount: Int64 = -1) throws
        -> Bool
    {
        guard !data.isEmpty else { throw ServareShortcutError.emptyInput }
        let limits = ClipboardLimits(defaults: preferences)
        guard data.count <= limits.mediaBytes else { throw ServareShortcutError.mediaTooLarge }
        if type?.conforms(to: .plainText) == true,
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16)
        {
            return try saveText(text, changeCount: changeCount)
        }
        let media = try rootURL().appendingPathComponent("Media", isDirectory: true)
        let suppliedExtension = (filename as NSString).pathExtension
        let ext =
            suppliedExtension.isEmpty ? (type?.preferredFilenameExtension ?? "") : suppliedExtension
        return try ClipboardHistory.withStorageLock(directory: media) {
            let content = try ClipboardMediaStore(directory: media).save(
                data, extension: ext, isImage: type?.conforms(to: .image) == true,
                limit: limits.mediaBytes)
            return try saveText(content, changeCount: changeCount)
        }
    }

    #if os(iOS)
        func saveImportedItem(_ item: ClipboardImportItem, changeCount: Int64) throws -> Bool {
            let added = try ClipboardHistory.saveImported(
                item, changeCount: changeCount,
                to: openStore(), policy: .keepExisting,
                limits: ClipboardLimits(defaults: preferences))
            try didChange()
            return added
        }
    #endif

    func saveFile(_ item: IntentFile) async throws -> Bool {
        let accessed = item.fileURL?.startAccessingSecurityScopedResource() ?? false
        defer { if accessed { item.fileURL?.stopAccessingSecurityScopedResource() } }
        if let url = item.fileURL {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= ClipboardLimits(defaults: preferences).mediaBytes else {
                throw ServareShortcutError.mediaTooLarge
            }
        }
        var type = item.type ?? UTType(filenameExtension: (item.filename as NSString).pathExtension)
        if #available(iOS 18, macOS 15, *), type == nil {
            type = item.availableContentTypes.first
        }
        let data: Data
        if #available(iOS 18, macOS 15, *), let type {
            data = try await item.data(contentType: type)
        } else if let url = item.fileURL {
            data = try Data(contentsOf: url, options: .mappedIfSafe)
        } else {
            data = item.data
        }
        return try saveData(data, filename: item.filename, type: type)
    }

    func find(query: String, limit: Int) throws -> [IntentFile] {
        guard (1...500).contains(limit) else { throw ServareShortcutError.invalidLimit }
        let store = try openStore()
        try ClipboardLimits(defaults: preferences).prune(store)
        let entries = try store.getEntries().filter {
            query.isEmpty || $0.content.localizedCaseInsensitiveContains(query)
        }.prefix(limit)
        return try entries.map { entry in
            if entry.content.hasPrefix("[MEDIA:IMAGE]") || entry.content.hasPrefix("[MEDIA:FILE]") {
                let directory = try rootURL().appendingPathComponent("Media")
                guard let url = ClipboardMediaStore(directory: directory).url(for: entry.content),
                    FileManager.default.fileExists(atPath: url.path)
                else {
                    throw ServareShortcutError.missingMedia
                }
                return IntentFile(
                    fileURL: url, filename: url.lastPathComponent,
                    type: UTType(filenameExtension: url.pathExtension))
            }
            return IntentFile(
                data: Data(entry.content.utf8), filename: "Clipboard-\(entry.id).txt",
                type: .plainText)
        }
    }

    func clear() throws {
        let store = try openStore()
        let entries = try store.getEntries()
        try ClipboardHistory.delete(entries.map(\.id), from: store)
        try didChange()
    }
}

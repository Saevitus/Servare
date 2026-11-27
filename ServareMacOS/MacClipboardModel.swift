import AppKit
import CryptoKit
import Observation
import UniformTypeIdentifiers
import Vision

@MainActor
@Observable
final class MacClipboardModel {
    private(set) var entries: [ClipboardEntry] = []
    private(set) var pinnedIDs: Set<Int64> = []
    var errorMessage: String?
    var isPaused = false
    let keybinds = MacKeybinds()
    var status = ""
    struct CopyMetadata: Codable {
        var application: String?
        var bundleIdentifier: String?
        let firstRecorded: Date
        var lastCopied: Date
        var copies: Int
    }

    private var copyMetadata: [String: CopyMetadata] = [:]
    private var metadataURL: URL?
    private var clipboardSound: NSSound?
    private var store: ClipboardStore?
    private var mediaURL: URL?
    private var lastChangeCount = NSPasteboard.general.changeCount
    private var shortcutRevisionURL: URL?
    private var lastShortcutRevision: String?

    init() {
        do {
            let root = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask, appropriateFor: nil, create: true
            )
            .appendingPathComponent("Saev-it", isDirectory: true)
            let media = root.appendingPathComponent("Media", isDirectory: true)
            try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
            metadataURL = root.appendingPathComponent("copy_metadata.json")
            if let metadataURL, let data = try? Data(contentsOf: metadataURL),
                let saved = try? JSONDecoder().decode([String: CopyMetadata].self, from: data) {
                copyMetadata = saved
            }
            mediaURL = media
            shortcutRevisionURL = root.appendingPathComponent("shortcuts_revision")
            store = try ClipboardStore(dbPath: root.appendingPathComponent("saevit.sqlite").path)
            refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
        Task { await monitor() }
    }

    private func monitor() async {
        while !Task.isCancelled {
            if let shortcutRevisionURL {
                let revision = try? String(contentsOf: shortcutRevisionURL, encoding: .utf8)
                if revision != lastShortcutRevision {
                    lastShortcutRevision = revision
                    refresh()
                }
            }
            let count = NSPasteboard.general.changeCount
            if count != lastChangeCount {
                lastChangeCount = count
                if !isPaused { capture() }
            }
            do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
        }
    }

    func media(for entry: ClipboardEntry) -> URL? {
        guard let mediaURL else { return nil }
        return ClipboardMediaStore(directory: mediaURL).url(for: entry.content)
    }

    func title(for entry: ClipboardEntry) -> String {
        if let url = media(for: entry) { return url.lastPathComponent }
        return entry.content
    }

    func refresh() {
        do {
            if let store { try ClipboardLimits(defaults: .standard).prune(store) }
            (entries, pinnedIDs) = try ClipboardHistory.orderedEntries(store?.getEntries() ?? [])
            let keys = Set(entries.map { metadataKey($0.content) })
            let retained = copyMetadata.filter { keys.contains($0.key) }
            if retained.count != copyMetadata.count {
                copyMetadata = retained
                persistMetadata()
            }
        } catch { errorMessage = error.localizedDescription }
    }

    private func save(_ text: String, source: NSRunningApplication? = nil, playCaptureSound: Bool = true) {
        guard !text.isEmpty else { return }
        do {
            guard let store else { return }
            let added = try ClipboardHistory.save(
                text, changeCount: Int64(NSPasteboard.general.changeCount),
                to: store, policy: .moveToTop, limits: ClipboardLimits(defaults: .standard))
            recordCopy(text, source: source)
            refresh()
            if added, playCaptureSound, UserDefaults.standard.bool(forKey: "clipboardSoundEnabled") {
                previewClipboardSound()
            }
        } catch { errorMessage = error.localizedDescription }
    }

    func togglePin(_ entry: ClipboardEntry) {
        do {
            try ClipboardHistory.setPinned(!pinnedIDs.contains(entry.id), content: entry.content)
            refresh()
        } catch { errorMessage = error.localizedDescription }
    }

    func metadata(for entry: ClipboardEntry) -> CopyMetadata? {
        copyMetadata[metadataKey(entry.content)]
    }

    private func metadataKey(_ content: String) -> String {
        SHA256.hash(data: Data(content.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func recordCopy(_ content: String, source: NSRunningApplication?) {
        let key = metadataKey(content)
        let now = Date()
        var metadata = copyMetadata[key] ?? CopyMetadata(
            application: source?.localizedName, bundleIdentifier: source?.bundleIdentifier,
            firstRecorded: now, lastCopied: now, copies: 0)
        metadata.lastCopied = now
        metadata.copies += 1
        if let source, source.bundleIdentifier != Bundle.main.bundleIdentifier {
            metadata.application = source.localizedName
            metadata.bundleIdentifier = source.bundleIdentifier
        }
        copyMetadata[key] = metadata
        persistMetadata()
    }

    private func persistMetadata() {
        do {
            if let metadataURL {
                try JSONEncoder().encode(copyMetadata).write(to: metadataURL, options: .atomic)
            }
        } catch { errorMessage = "Could not save copy metadata: \(error.localizedDescription)" }
    }

    func previewClipboardSound() {
        playSound(UserDefaults.standard.string(forKey: "clipboardSoundName") ?? "Snip")
    }

    func previewSelectionSound() {
        playSound(UserDefaults.standard.string(forKey: "selectionSoundName") ?? "Select")
    }

    private func playSelectionSound() {
        if UserDefaults.standard.bool(forKey: "selectionSoundEnabled") {
            previewSelectionSound()
        }
    }

    private func playSound(_ name: String) {
        let assetName: String
        switch name {
        case "Paper": assetName = "ClipboardPaper"
        case "Knock": assetName = "ClipboardKnock"
        case "Soft Knock": assetName = "ClipboardSoftKnock"
        case "Select": assetName = "ClipboardSelect"
        default: assetName = "ClipboardSnip"
        }
        guard let asset = NSDataAsset(name: assetName), let sound = NSSound(data: asset.data) else {
            errorMessage = "Could not load the clipboard sound."
            return
        }
        clipboardSound?.stop()
        clipboardSound = sound
        if !sound.play() {
            errorMessage = "Could not play the clipboard sound. Check your audio output and try Preview again."
        }
    }

    func capture() {
        let board = NSPasteboard.general
        let excluded = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
        guard
            !excluded.contains(where: {
                board.types?.contains(NSPasteboard.PasteboardType($0)) == true
            })
        else {
            return
        }
        do {
            if let urls = board.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) as? [URL],
                !urls.isEmpty
            {
                for url in urls {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    let limit = ClipboardLimits(defaults: .standard).mediaBytes
                    guard size <= limit else { continue }
                    try saveMedia(
                        Data(contentsOf: url, options: .mappedIfSafe), extension: url.pathExtension,
                        isImage: UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true)
                }
            } else if let imageType = board.types?.first(where: { UTType($0.rawValue)?.conforms(to: .image) == true }),
                let data = board.data(forType: imageType)
            {
                let ext = UTType(imageType.rawValue)?.preferredFilenameExtension ?? "png"
                try saveMedia(data, extension: ext, isImage: true)
            } else if let text = board.string(forType: .string) {
                save(text, source: NSWorkspace.shared.frontmostApplication)
            }
        } catch { errorMessage = error.localizedDescription }
    }

    private func saveMedia(_ data: Data, extension ext: String, isImage: Bool) throws {
        guard let mediaURL else { return }
        let limits = ClipboardLimits(defaults: .standard)
        try ClipboardHistory.withStorageLock(directory: mediaURL) {
            let content = try ClipboardMediaStore(directory: mediaURL).save(
                data, extension: ext, isImage: isImage, limit: limits.mediaBytes)
            save(content, source: NSWorkspace.shared.frontmostApplication)
        }
    }

    func copyText(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setString(text, forType: .string) else {
            errorMessage = "Could not copy this text."
            return
        }
        lastChangeCount = board.changeCount
        save(text, playCaptureSound: false)
        playSelectionSound()
        status = "Copied to clipboard"
    }

    @discardableResult
    func copy(_ entry: ClipboardEntry) -> Bool {
        let board = NSPasteboard.general
        board.clearContents()
        let success: Bool
        if let url = media(for: entry) {
            if entry.content.hasPrefix("[MEDIA:IMAGE]"),
                let type = UTType(filenameExtension: url.pathExtension),
                let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
                let item = NSPasteboardItem()
                item.setData(data, forType: NSPasteboard.PasteboardType(type.identifier))
                success = board.writeObjects([item])
            } else {
                success = board.writeObjects([url as NSURL])
            }
        } else {
            success = board.setString(entry.content, forType: .string)
        }
        lastChangeCount = board.changeCount
        if success {
            save(entry.content, playCaptureSound: false)
            playSelectionSound()
            status = "Copied to clipboard"
        } else {
            errorMessage = "Could not copy this item."
        }
        return success
    }

    func clearClipboard() {
        NSPasteboard.general.clearContents()
        lastChangeCount = NSPasteboard.general.changeCount
        status = "Clipboard cleared"
    }

    func clearHistory() {
        do {
            if let store { try ClipboardHistory.delete(entries.map(\.id), from: store) }
            refresh()
            status = "History cleared"
        } catch { errorMessage = error.localizedDescription }
    }

    func delete(_ ids: Set<Int64>) {
        do {
            if let store { try ClipboardHistory.delete(Array(ids), from: store) }
            refresh()
        } catch { errorMessage = error.localizedDescription }
    }

    func edit(_ entry: ClipboardEntry, text: String) {
        guard !text.isEmpty, text != entry.content else { return }
        do {
            if let store {
                try ClipboardHistory.replace(entry.id, with: text, changeCount: 0, in: store)
                if let metadata = copyMetadata.removeValue(forKey: metadataKey(entry.content)) {
                    copyMetadata[metadataKey(text)] = metadata
                    persistMetadata()
                }
            }
            refresh()
        } catch { errorMessage = error.localizedDescription }
    }

    func extractText(from url: URL) async {
        do {
            let text = try await Task.detached {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                try VNImageRequestHandler(url: url).perform([request])
                return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: "\n")
            }.value
            if text.isEmpty {
                status = "No text found"
            } else {
                copyText(text)
                status = "Extracted text copied and saved"
            }
        } catch { errorMessage = error.localizedDescription }
    }
}

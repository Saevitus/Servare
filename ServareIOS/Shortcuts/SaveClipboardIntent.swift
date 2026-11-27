import AppIntents
import Foundation
import UniformTypeIdentifiers

#if os(iOS)
    import UIKit
    import ServāreCore
#else
    import AppKit
#endif

struct SaveSaevItClipboardIntent: AppIntent {
    static let title: LocalizedStringResource = "Save Current Clipboard to Servāre"
    static let description = IntentDescription(
        "Save the current clipboard. On iOS this opens Servāre to access clipboard contents.")
    #if os(iOS)
        // older ios versions use this flag to open the app
        @available(iOS, introduced: 17, deprecated: 26)
        static var openAppWhenRun: Bool { true }
        @available(iOS 26, macOS 26, *)
        static var supportedModes: IntentModes { .foreground }
    #endif

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        do {
            let added: Bool
            #if os(iOS)
                let board = UIPasteboard.general
                let count = Int64(board.changeCount)
                let providers = board.itemProviders
                guard !providers.isEmpty else { throw ServareShortcutError.clipboardUnavailable }
                let limits = ClipboardLimits(
                    defaults: UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard)
                var savedAny = false
                for provider in providers {
                    let item = try await ClipboardItemLoader.load(
                        provider, limit: limits.mediaBytes)
                    let saved: Bool
                    switch item {
                    case .text(let text):
                        saved = try await ShortcutClipboardStore.shared.saveText(
                            text, changeCount: count)
                    case .livePhoto:
                        saved = try await ShortcutClipboardStore.shared.saveImportedItem(
                            item, changeCount: count)
                    case .media(let data, let fileExtension, let isImage):
                        let type =
                            UTType(filenameExtension: fileExtension) ?? (isImage ? .image : .data)
                        saved = try await ShortcutClipboardStore.shared.saveData(
                            data, filename: "Clipboard." + fileExtension, type: type,
                            changeCount: count)
                    }
                    savedAny = savedAny || saved
                }
                added = savedAny
            #else
                let board = NSPasteboard.general
                let excluded = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
                guard
                    !excluded.contains(where: {
                        board.types?.contains(NSPasteboard.PasteboardType($0)) == true
                    })
                else {
                    throw ServareShortcutError.clipboardUnavailable
                }
                if let urls = board.readObjects(
                    forClasses: [NSURL.self],
                    options: [.urlReadingFileURLsOnly: true]) as? [URL],
                    let url = urls.first
                {
                    added = try await ShortcutClipboardStore.shared.saveFile(
                        IntentFile(fileURL: url))
                } else if let imageType = board.types?.first(where: {
                    UTType($0.rawValue)?.conforms(to: .image) == true
                }),
                    let data = board.data(forType: imageType)
                {
                    let type = UTType(imageType.rawValue) ?? .png
                    added = try await ShortcutClipboardStore.shared.saveData(
                        data, filename: "Clipboard." + (type.preferredFilenameExtension ?? "png"),
                        type: type,
                        changeCount: Int64(board.changeCount))
                } else if let text = board.string(forType: .string), !text.isEmpty {
                    added = try await ShortcutClipboardStore.shared.saveText(
                        text, changeCount: Int64(board.changeCount))
                } else {
                    throw ServareShortcutError.clipboardUnavailable
                }
            #endif
            #if os(iOS)
                await IOSNotificationPreferences.notifyShortcutSave(added: added)
            #endif
            return .result(value: added)
        } catch {
            #if os(iOS)
                await IOSNotificationPreferences.notifyShortcutSave(error: error)
            #endif
            throw error
        }
    }
}

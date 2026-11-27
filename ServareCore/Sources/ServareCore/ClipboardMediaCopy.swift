import Foundation
import UniformTypeIdentifiers

#if os(iOS)
    import UIKit
#endif

#if os(iOS)
    @MainActor
    public enum ClipboardMediaCopy {
        public static func copy(_ url: URL) throws {
            // paste image bytes so the host inserts an image
            if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) {
                let data = try Data(contentsOf: url)
                guard !data.isEmpty else { throw ClipboardImportError.empty }
                UIPasteboard.general.setItems([[type.identifier: data]], options: [.localOnly: false])
                return
            }
            guard FileManager.default.fileExists(atPath: url.path),
                let provider = NSItemProvider(contentsOf: url)
            else { throw ClipboardImportError.unsupported }
            UIPasteboard.general.setItemProviders([provider], localOnly: false, expirationDate: nil)
        }
    }
#endif

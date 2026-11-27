import Foundation
import ImageIO
import SwiftUI

actor MacClipboardImageLoader {
    static let shared = MacClipboardImageLoader()

    private final class CachedImage: NSObject {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private let cache = NSCache<NSString, CachedImage>()

    init() {
        cache.totalCostLimit = 32 * 1_048_576
        cache.countLimit = 200
    }

    func image(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let metadata = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let version = metadata?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let key = "\(url.path)|\(maxPixelSize)|\(version)|\(metadata?.fileSize ?? 0)" as NSString
        if let cached = cache.object(forKey: key) { return cached.image }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                    kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary), !Task.isCancelled
        else { return nil }
        cache.setObject(CachedImage(image), forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}

struct MacClipboardImage: View {
    let url: URL
    let maxPointSize: CGFloat
    @Environment(\.displayScale) private var displayScale
    @State private var image: CGImage?

    private var pixelSize: Int { max(1, Int((maxPointSize * displayScale).rounded(.up))) }

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: displayScale)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: "\(url.path)|\(pixelSize)") {
            image = nil
            let loaded = await MacClipboardImageLoader.shared.image(at: url, maxPixelSize: pixelSize)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}

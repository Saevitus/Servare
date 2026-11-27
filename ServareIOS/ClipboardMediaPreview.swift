import AVKit
import PhotosUI
import QuickLook
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

enum ClipboardVisualMedia {
    enum Kind {
        case image, video, livePhoto, other
    }

    static func kind(for url: URL) -> Kind {
        if url.pathExtension.lowercased() == "pvt" { return .livePhoto }
        guard let type = UTType(filenameExtension: url.pathExtension) else { return .other }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .image) { return .image }
        return .other
    }
}

struct ClipboardMediaPreview: View {
    let url: URL
    let isContextPreview: Bool

    var body: some View {
        switch ClipboardVisualMedia.kind(for: url) {
        case .video:
            ClipboardVideoPreview(url: url, muted: isContextPreview)
        case .livePhoto:
            ClipboardLivePhotoPreview(url: url)
        case .image:
            if isContextPreview {
                ClipboardMediaThumbnail(
                    url: url, size: CGSize(width: 320, height: 320), contentMode: .fit)
            } else {
                ClipboardQuickLookPreview(url: url)
            }
        case .other:
            ClipboardQuickLookPreview(url: url)
        }
    }
}

struct ClipboardMediaThumbnail: View {
    let url: URL
    var size = CGSize(width: 320, height: 100)
    var contentMode: ContentMode = .fill
    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            Color.black.opacity(0.08)
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            }
            if ClipboardVisualMedia.kind(for: url) != .image {
                Image(systemName: "play.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.white)
                    .shadow(radius: 3)
            }
        }
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: size,
                scale: displayScale, representationTypes: .thumbnail)
            do {
                let representation = try await QLThumbnailGenerator.shared
                    .generateBestRepresentation(for: request)
                guard !Task.isCancelled else { return }
                image = representation.uiImage
            } catch {
                image = nil
            }
        }
    }
}

private struct ClipboardVideoPreview: UIViewControllerRepresentable {
    let url: URL
    let muted: Bool

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.allowsPictureInPicturePlayback = false
        controller.player = AVPlayer(url: url)
        controller.player?.isMuted = muted
        controller.player?.play()
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.pause()
        controller.player = nil
    }
}

private struct ClipboardQuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {
        if context.coordinator.url != url {
            context.coordinator.url = url
            controller.reloadData()
        }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL
        init(url: URL) { self.url = url }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int)
            -> any QLPreviewItem
        {
            url as NSURL
        }
    }
}

private struct ClipboardLivePhotoPreview: UIViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: nil)) ?? []
        let resources = files.filter {
            let kind = ClipboardVisualMedia.kind(for: $0)
            return kind == .image || kind == .video
        }
        context.coordinator.request = PHLivePhoto.request(
            withResourceFileURLs: resources, placeholderImage: nil,
            targetSize: .zero, contentMode: .aspectFit
        ) { [weak view] photo, info in
            guard info[PHLivePhotoInfoIsDegradedKey] as? Bool != true else { return }
            Task { @MainActor in
                view?.livePhoto = photo
                view?.startPlayback(with: .full)
            }
        }
        return view
    }

    func updateUIView(_ view: PHLivePhotoView, context: Context) {}

    static func dismantleUIView(_ view: PHLivePhotoView, coordinator: Coordinator) {
        view.stopPlayback()
        if let request = coordinator.request { PHLivePhoto.cancelRequest(withRequestID: request) }
    }

    final class Coordinator {
        var request: PHLivePhotoRequestID?
    }
}

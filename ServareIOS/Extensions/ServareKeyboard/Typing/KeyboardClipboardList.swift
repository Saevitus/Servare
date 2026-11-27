import ServāreCore
import SwiftUI
import UIKit
import QuickLook
import QuickLookThumbnailing
import Vision
import UniformTypeIdentifiers

struct KeyboardClipboardList: UIViewRepresentable {
    let entries: [ClipboardEntry]
    let pinnedIDs: Set<Int64>
    let foreground: UIColor
    let background: UIColor
    let scrollID: Int
    let content: (ClipboardEntry) -> (String, UIImage?)
    let select: (ClipboardEntry) -> Void
    let pasteText: (String) -> Void
    let historyChanged: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context ctx: Context) -> UITableView {
        let table = UITableView(frame: .zero, style: .plain)
        table.register(UITableViewCell.self, forCellReuseIdentifier: "ClipboardItem")
        table.dataSource = ctx.coordinator
        table.delegate = ctx.coordinator
        // paint blank space so the keyboard host accepts touches there
        table.backgroundColor = background
        table.isOpaque = false
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 56
        table.separatorInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        table.separatorColor = foreground.withAlphaComponent(0.1)
        table.contentInsetAdjustmentBehavior = .never
        table.alwaysBounceVertical = true
        table.canCancelContentTouches = true
        table.keyboardDismissMode = .none
        return table
    }

    func updateUIView(_ table: UITableView, context ctx: Context) {
        let prev = ctx.coordinator.parent
        let reload =
            !prev.entries.elementsEqual(
                entries, by: { $0.id == $1.id && $0.content == $1.content })
            || prev.pinnedIDs != pinnedIDs
            || prev.foreground != foreground
        ctx.coordinator.parent = self
        table.backgroundColor = background
        if reload { table.reloadData() }
        if reload || prev.scrollID != scrollID {
            table.setContentOffset(
                CGPoint(x: 0, y: -table.adjustedContentInset.top),
                animated: !reload && !UIAccessibility.isReduceMotionEnabled)
        }
    }

    final class Coordinator: NSObject, UITableViewDataSource, UITableViewDelegate {
        var parent: KeyboardClipboardList

        init(_ parent: KeyboardClipboardList) {
            self.parent = parent
        }

        func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
            parent.entries.count
        }

        func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath)
            -> UITableViewCell
        {
            let cell = tableView.dequeueReusableCell(
                withIdentifier: "ClipboardItem", for: indexPath)
            let (text, image) = parent.content(parent.entries[indexPath.row])
            var cfg = cell.defaultContentConfiguration()
            cfg.text = text
            cfg.textProperties.font = .systemFont(ofSize: 14)
            cfg.textProperties.color = parent.foreground
            cfg.textProperties.numberOfLines = 2
            cfg.image = image
            let imageSize = CGSize(width: 38, height: 38)
            cfg.imageProperties.maximumSize = imageSize
            cfg.imageProperties.reservedLayoutSize = image == nil ? .zero : imageSize
            cfg.directionalLayoutMargins = NSDirectionalEdgeInsets(
                top: 9, leading: 12, bottom: 9, trailing: 12)
            if parent.pinnedIDs.contains(parent.entries[indexPath.row].id) {
                let pin = UIImageView(image: UIImage(systemName: "pin.fill"))
                pin.tintColor = parent.foreground.withAlphaComponent(0.6)
                pin.frame = CGRect(x: 0, y: 0, width: 14, height: 18)
                pin.contentMode = .scaleAspectFit
                cell.accessoryView = pin
            } else { cell.accessoryView = nil }
            cell.contentConfiguration = cfg
            cell.backgroundColor = parent.background
            cell.contentView.backgroundColor = parent.background
            var background = UIBackgroundConfiguration.listPlainCell()
            background.backgroundColor = parent.background
            cell.backgroundConfiguration = background
            return cell
        }

        func tableView(
            _ tableView: UITableView,
            contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
        ) -> UIContextMenuConfiguration? {
            guard parent.entries.indices.contains(indexPath.row) else { return nil }
            let entry = parent.entries[indexPath.row]
            return UIContextMenuConfiguration(identifier: nil, previewProvider: {
                if let root = SharedContainer.groupURL,
                    let url = ClipboardMediaStore(directory: root.appendingPathComponent("Media")).url(for: entry.content) {
                    let preview: UIViewController
                    if UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
                        preview = ClipboardImagePreview(url: url)
                    } else {
                        preview = ClipboardFilePreview(url: url)
                    }
                    preview.preferredContentSize = CGSize(width: 300, height: 240)
                    return preview
                }
                let preview = UIViewController()
                let text = UITextView()
                text.text = entry.content
                text.isEditable = false
                text.font = .preferredFont(forTextStyle: .body)
                text.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 16, right: 12)
                preview.view = text
                preview.preferredContentSize = CGSize(width: 300, height: 200)
                return preview
            }) { [weak self, weak tableView] _ in
                guard let self, let tableView else { return nil }
                return self.menu(for: entry, in: tableView)
            }
        }

        private func menu(for entry: ClipboardEntry, in table: UITableView) -> UIMenu {
            let root = SharedContainer.groupURL
            let url = root.flatMap {
                ClipboardMediaStore(directory: $0.appendingPathComponent("Media")).url(for: entry.content)
            }
            let defaults = UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard
            var actions: [UIAction] = []
            func action(_ title: String, _ image: String, _ handler: @escaping () -> Void) -> UIAction {
                UIAction(title: title, image: UIImage(systemName: image)) { _ in handler() }
            }
            let pinned = parent.pinnedIDs.contains(entry.id)
            actions.append(action(pinned ? "Unpin" : "Pin", pinned ? "pin.slash" : "pin") {
                do {
                    try ClipboardHistory.setPinned(!pinned, content: entry.content)
                    self.parent.historyChanged()
                } catch { self.showError(error, from: table) }
            })
            let type = url.flatMap { UTType(filenameExtension: $0.pathExtension) }
            let visualMedia = type?.conforms(to: .image) == true || type?.conforms(to: .movie) == true
            actions.append(action(url == nil ? "Paste" : "Prepare for Paste", "doc.on.clipboard") {
                self.parent.select(entry)
            })
            if url == nil, defaults.bool(forKey: "enableTextFormatting") {
                actions.append(action("Paste as lowercase", "textformat.size.smaller") { self.parent.pasteText(entry.content.lowercased()) })
                actions.append(action("Paste as uppercase", "textformat.size.larger") { self.parent.pasteText(entry.content.uppercased()) })
                actions.append(action("Paste as plain text", "textformat") { self.parent.pasteText(entry.content) })
            }
            if let url, UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
                actions.append(action("Extract and Paste Text", "text.viewfinder") {
                    Task {
                        do {
                            let text = try await Task.detached {
                                let request = VNRecognizeTextRequest()
                                request.recognitionLevel = .accurate
                                try VNImageRequestHandler(url: url).perform([request])
                                return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                            }.value
                            guard !text.isEmpty else { throw ClipboardImportError.empty }
                            self.parent.pasteText(text)
                        } catch { self.showError(error, from: table) }
                    }
                })
            } else if let url, !visualMedia,
                let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                size <= 1_000_000,
                let text = try? String(contentsOf: url, encoding: .utf8) {
                actions.append(action("Paste as text", "doc.plaintext") { self.parent.pasteText(text) })
            }
            actions.append(action("Share", "square.and.arrow.up") {
                let activity = UIActivityViewController(activityItems: url.map { [$0 as Any] } ?? [entry.content], applicationActivities: nil)
                activity.popoverPresentationController?.sourceView = table
                activity.popoverPresentationController?.sourceRect = table.rectForRow(at: IndexPath(row: self.parent.entries.firstIndex(where: { $0.id == entry.id }) ?? 0, section: 0))
                self.present(activity, from: table)
            })
            let delete = action("Delete", "trash") {
                self.updateHistory(in: table) { store in
                    try ClipboardHistory.delete([entry.id], from: store)
                }
            }
            delete.attributes = .destructive
            actions.append(delete)
            return UIMenu(children: actions)
        }

        private func updateHistory(in table: UITableView, operation: (ClipboardStore) throws -> Void) {
            do {
                guard let root = SharedContainer.groupURL else { throw ClipboardImportError.unsupported }
                let store = try ClipboardStore(dbPath: root.appendingPathComponent("saevit.sqlite").path)
                try operation(store)
                parent.historyChanged()
            } catch { showError(error, from: table) }
        }

        private func present(_ controller: UIViewController, from view: UIView) {
            var responder: UIResponder? = view
            while let current = responder {
                if let presenter = current as? UIViewController {
                    presenter.present(controller, animated: true)
                    return
                }
                responder = current.next
            }
        }

        private func showError(_ error: Error, from table: UITableView) {
            let alert = UIAlertController(title: "Couldn’t complete action", message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, from: table)
        }

        func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
            tableView.deselectRow(at: indexPath, animated: true)
            guard parent.entries.indices.contains(indexPath.row) else { return }
            parent.select(parent.entries[indexPath.row])
        }
    }
}

// show images directly so opening the menu doesn't start quick look
private final class ClipboardImagePreview: UIViewController {
    private let url: URL
    private var loadTask: Task<Void, Never>?

    init(url: URL) {
        self.url = url
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        view = imageView
        let url = url
        loadTask = Task { [weak imageView] in
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: CGSize(width: 300, height: 240),
                scale: 2, representationTypes: .thumbnail)
            do {
                let thumbnail = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
                guard !Task.isCancelled else { return }
                imageView?.image = thumbnail.uiImage
            } catch {
                imageView?.image = UIImage(systemName: "photo")
            }
        }
    }

    deinit { loadTask?.cancel() }
}

private final class ClipboardFilePreview: QLPreviewController, QLPreviewControllerDataSource {
    private let url: URL

    init(url: URL) {
        self.url = url
        super.init(nibName: nil, bundle: nil)
        dataSource = self
    }

    required init?(coder: NSCoder) { nil }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
        url as NSURL
    }
}

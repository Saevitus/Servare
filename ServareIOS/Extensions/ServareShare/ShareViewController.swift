import Foundation
import ImageIO
import ServāreCore
import UIKit
import UniformTypeIdentifiers

@MainActor
final class ShareViewController: UIViewController {
    private let editor = ShareEditorController()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        let navigation = UINavigationController(rootViewController: editor)
        editor.extensionContextProvider = { [weak self] in self?.extensionContext }
        addChild(navigation)
        navigation.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(navigation.view)
        NSLayoutConstraint.activate([
            navigation.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            navigation.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            navigation.view.topAnchor.constraint(equalTo: view.topAnchor),
            navigation.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        navigation.didMove(toParent: self)
    }
}

@MainActor
private final class ShareEditorController: UITableViewController {
    var extensionContextProvider: (() -> NSExtensionContext?)?
    private var drafts: [ShareDraft] = []
    private var task: Task<Void, Never>?
    private var status = "Loading attachments…"
    private var loading = true
    private var saving = false
    private let writer = ShareClipboardWriter()

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Servāre"
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Save", style: .done, target: self, action: #selector(save))
        navigationItem.rightBarButtonItem?.isEnabled = false
        tableView.keyboardDismissMode = .interactive
        task = Task { [weak self] in await self?.loadAttachments() }
    }

    private func loadAttachments() async {
        let defaults = UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard
        let limit = ClipboardLimits(defaults: defaults).mediaBytes
        let items = extensionContextProvider?()?.inputItems as? [NSExtensionItem] ?? []
        var failures: [String] = []
        for item in items {
            let providers = item.attachments ?? []
            if providers.isEmpty, let text = item.attributedContentText?.string, !text.isEmpty {
                drafts.append(ShareDraft(item: .text(text), suggestedName: nil))
            }
            for provider in providers {
                guard !Task.isCancelled else { return }
                do {
                    let payload = try await ClipboardItemLoader.load(provider, limit: limit)
                    guard !Task.isCancelled else { return }
                    drafts.append(ShareDraft(item: payload, suggestedName: provider.suggestedName))
                } catch {
                    failures.append(error.localizedDescription)
                }
            }
        }
        loading = false
        status =
            drafts.isEmpty ? "No supported content was shared." : "Save to your clipboard history."
        if !failures.isEmpty {
            status += " \(failures.count) attachment(s) couldn’t be loaded: \(failures[0])"
        }
        navigationItem.rightBarButtonItem?.isEnabled = !drafts.isEmpty
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { drafts.count + 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : 2
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int)
        -> String?
    {
        section == 0 ? "Save to" : "Attachment \(section)"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int)
        -> String?
    {
        section == 0 ? status : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath)
        -> UITableViewCell
    {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.selectionStyle = .none
        if indexPath.section == 0 {
            var content = cell.defaultContentConfiguration()
            content.text = "Clipboard History"
            content.image = UIImage(systemName: "clipboard")
            cell.contentConfiguration = content
            if loading || saving {
                let spinner = UIActivityIndicatorView(style: .medium)
                spinner.startAnimating()
                cell.accessoryView = spinner
            }
            return cell
        }
        let draft = drafts[indexPath.section - 1]
        if indexPath.row == 0 {
            var content = cell.defaultContentConfiguration()
            content.text = draft.kind
            content.secondaryText = draft.summary
            content.secondaryTextProperties.numberOfLines = 3
            content.image = draft.thumbnail ?? UIImage(systemName: draft.symbol)
            content.imageProperties.maximumSize = CGSize(width: 72, height: 72)
            cell.contentConfiguration = content
        } else {
            let input: UIView
            if case .text = draft.item {
                draft.textView.isEditable = !saving && !draft.saved
                input = draft.textView
            } else {
                draft.nameField.isEnabled = !saving && !draft.saved
                input = draft.nameField
            }
            input.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(input)
            NSLayoutConstraint.activate([
                input.leadingAnchor.constraint(
                    equalTo: cell.contentView.layoutMarginsGuide.leadingAnchor),
                input.trailingAnchor.constraint(
                    equalTo: cell.contentView.layoutMarginsGuide.trailingAnchor),
                input.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 10),
                input.bottomAnchor.constraint(
                    equalTo: cell.contentView.bottomAnchor, constant: -10),
                input.heightAnchor.constraint(
                    greaterThanOrEqualToConstant: input is UITextView ? 140 : 32),
            ])
        }
        return cell
    }

    @objc private func save() {
        guard !saving, !loading else { return }
        view.endEditing(true)
        saving = true
        status = "Saving…"
        navigationItem.rightBarButtonItem?.isEnabled = false
        navigationItem.leftBarButtonItem?.isEnabled = false
        tableView.reloadData()
        task = Task { [weak self] in
            guard let self else { return }
            var failures: [String] = []
            for draft in drafts where !draft.saved {
                do {
                    let payload: ClipboardImportItem
                    if case .text = draft.item {
                        payload = .text(draft.textView.text)
                    } else {
                        payload = draft.item
                    }
                    try await writer.save(payload, name: draft.nameField.text ?? "")
                    draft.saved = true
                } catch {
                    failures.append(error.localizedDescription)
                }
            }
            saving = false
            if failures.isEmpty {
                extensionContextProvider?()?.completeRequest(returningItems: nil)
            } else {
                status = failures[0]
                navigationItem.rightBarButtonItem?.isEnabled = true
                navigationItem.leftBarButtonItem?.isEnabled = true
                tableView.reloadData()
                let alert = UIAlertController(
                    title: "Some items couldn’t be saved", message: failures[0],
                    preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }

    @objc private func cancel() {
        guard !saving else { return }
        task?.cancel()
        extensionContextProvider?()?.completeRequest(returningItems: nil)
    }
}

@MainActor
private final class ShareDraft {
    let item: ClipboardImportItem
    let nameField = UITextField()
    let textView = UITextView()
    var saved = false
    var kind = "File"
    var symbol = "doc"
    var summary = ""
    var thumbnail: UIImage?

    init(item: ClipboardImportItem, suggestedName: String?) {
        self.item = item
        nameField.font = .preferredFont(forTextStyle: .body)
        nameField.adjustsFontForContentSizeCategory = true
        nameField.placeholder = "File name"
        nameField.accessibilityLabel = "File name"
        nameField.clearButtonMode = .whileEditing
        nameField.autocorrectionType = .no
        nameField.autocapitalizationType = .none
        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.backgroundColor = .clear
        textView.accessibilityLabel = "Shared text"
        switch item {
        case .text(let text):
            kind = URL(string: text)?.scheme != nil ? "Link" : "Text"
            symbol = kind == "Link" ? "link" : "text.alignleft"
            summary = "Edit the content below before saving."
            textView.text = text
        case .livePhoto:
            kind = "Live Photo"
            symbol = "livephoto"
            summary = "Original photo and motion"
            nameField.text = (suggestedName as NSString?)?.deletingPathExtension ?? "Live Photo"
        case .media(let data, let ext, let isImage):
            let type = UTType(filenameExtension: ext)
            kind = type?.conforms(to: .movie) == true ? "Video" : (isImage ? "Image" : "File")
            symbol = kind == "Video" ? "video" : (isImage ? "photo" : "doc")
            summary = [
                ext.uppercased(),
                ByteCountFormatter.string(
                    fromByteCount: Int64(data.count), countStyle: .file),
            ].filter { !$0.isEmpty }.joined(separator: " · ")
            nameField.text = (suggestedName as NSString?)?.deletingPathExtension ?? kind
            if isImage, let source = CGImageSourceCreateWithData(data as CFData, nil),
                let image = CGImageSourceCreateThumbnailAtIndex(
                    source, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 180,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                    ] as CFDictionary)
            {
                thumbnail = UIImage(cgImage: image)
            }
        }
    }
}

private nonisolated enum ShareSaveError: Error, LocalizedError {
    case unavailable
    var errorDescription: String? {
        "Shared clipboard storage is unavailable. Open Servāre and try again."
    }
}

private actor ShareClipboardWriter {
    func save(_ item: ClipboardImportItem, name: String) throws {
        guard let root = SharedContainer.groupURL else { throw ShareSaveError.unavailable }
        let defaults = UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard
        let limits = ClipboardLimits(defaults: defaults)
        let store = try ClipboardStore(dbPath: root.appendingPathComponent("saevit.sqlite").path)
        try ClipboardHistory.saveImported(
            item, preferredName: name, changeCount: -1,
            to: store, policy: .keepExisting, limits: limits)
    }
}

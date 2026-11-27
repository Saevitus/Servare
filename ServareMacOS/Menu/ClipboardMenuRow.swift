import AppKit
import SwiftUI

struct ClipboardMenuRow: View {
    let entry: ClipboardEntry
    let mediaURL: URL?
    let isPinned: Bool
    let isHighlighted: Bool
    let shortcut: Int?
    let keybinds: MacKeybinds
    let copy: () -> Void

    var body: some View {
        Button(action: copy) {
            HStack(spacing: 10) {
                if let url = mediaURL {
                    if entry.content.hasPrefix("[MEDIA:IMAGE]") {
                        MacClipboardImage(url: url, maxPointSize: 44).frame(width: 38, height: 44)
                    } else {
                        Image(systemName: "doc").frame(width: 38, height: 32)
                    }
                }
                Text(
                    mediaURL?.lastPathComponent
                        ?? entry.content.replacingOccurrences(of: "\n", with: " ")
                )
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                if isPinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary) }
                if let shortcut, let label = keybinds.quickCopyLabel(number: shortcut) {
                    Text(label).font(.caption).opacity(0.65)
                }
            }
            .padding(.horizontal, 9).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .foregroundStyle(isHighlighted ? Color.white : Color.primary)
            .background(
                isHighlighted ? Color.accentColor : Color.clear,
                in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(shortcut.flatMap { keybinds.quickCopyShortcut(number: $0) })
        .accessibilityLabel(
            mediaURL == nil ? entry.content : "Copy \(mediaURL?.lastPathComponent ?? "file")")
    }
}

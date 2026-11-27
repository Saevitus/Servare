import AppIntents

struct ServāreAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        #if os(iOS)
            AppShortcut(
                intent: GetPendingSaevItClipboardEventIntent(),
                phrases: ["Get the pending clipboard event from \(.applicationName)"],
                shortTitle: "Get Pending Event", systemImageName: "checkmark.circle")
            AppShortcut(
                intent: SavePendingSaevItClipboardEventIntent(),
                phrases: ["Save a pending clipboard event to \(.applicationName)"],
                shortTitle: "Save Pending Copy", systemImageName: "clipboard")
        #endif
        AppShortcut(
            intent: SaveSaevItItemIntent(), phrases: ["Save an item to \(.applicationName)"],
            shortTitle: "Save Item", systemImageName: "square.and.arrow.down")
        AppShortcut(
            intent: SaveSaevItClipboardIntent(),
            phrases: ["Save my clipboard to \(.applicationName)"],
            shortTitle: "Save Clipboard", systemImageName: "clipboard")
        AppShortcut(
            intent: FindSaevItItemsIntent(),
            phrases: ["Find clipboard items in \(.applicationName)"],
            shortTitle: "Find Clipboard Items", systemImageName: "magnifyingglass")
        AppShortcut(
            intent: ExtractSaevItImageTextIntent(),
            phrases: ["Extract image text with \(.applicationName)"],
            shortTitle: "Extract Image Text", systemImageName: "text.viewfinder")
        AppShortcut(
            intent: ClearSaevItHistoryIntent(), phrases: ["Clear history in \(.applicationName)"],
            shortTitle: "Clear History", systemImageName: "trash")
    }
}

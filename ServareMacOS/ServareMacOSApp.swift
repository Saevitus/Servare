import SwiftUI

@main
struct ServāreMacOSApp: App {
    @State private var model = MacClipboardModel()

    var body: some Scene {
        MenuBarExtra("Servāre", systemImage: "clipboard") {
            ClipboardMenuPanel(model: model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            MacSettingsView(model: model)
        }
    }
}

import ServāreCore
import SwiftUI

@main
struct ServāreIOSApp: App {
    let store: ClipboardStore

    init() {
        let fileManager = FileManager.default
        let dbUrl: URL

        if let groupURL = SharedContainer.groupURL {
            dbUrl = groupURL.appendingPathComponent("saevit.sqlite")
        } else {
            do {
                let directory = try fileManager.url(
                    for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                dbUrl = directory.appendingPathComponent("saevit.sqlite")
            } catch {
                fatalError("Could not locate clipboard storage: \(error)")
            }
        }


        do {
            store = try ClipboardStore(dbPath: dbUrl.path)
        } catch {
            fatalError("Failed to initialize database: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .modifier(SettingsAppearance())
        }
    }
}

//
//  ServareApp.swift
//  Servare
//
//  Created by saevitus on 27/11/2026.
//

import SwiftUI
import CoreData

@main
struct ServareApp: App {
    let persistenceController = PersistenceController.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
        }
    }
}

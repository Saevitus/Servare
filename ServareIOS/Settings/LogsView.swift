import ServāreCore
import SwiftUI

struct LogsView: View {
    @Environment(\.appPalette) private var palette
    @State private var logs = ""
    @State private var timer: Timer?

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            ScrollView {
                Text(logs)
                    .font(.system(size: 10, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
        }
        .navigationTitle("Debug Logs")
        .foregroundStyle(palette.primary)
        .toolbarBackground(palette.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            Button("Clear") {
                SharedLogger.clearLogs()
                logs = "Logs cleared."
            }
        }
        .onAppear {
            logs = SharedLogger.getLogs()
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
                logs = SharedLogger.getLogs()
            }
        }
        .onDisappear {
            timer?.invalidate()
        }
    }
}

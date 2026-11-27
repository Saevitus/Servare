import Foundation

public struct KeyboardActivity {
    private let root: URL
    private let id: String
    public static let lifetime: TimeInterval = 10

    public init(root: URL, id: String = UUID().uuidString) {
        self.root = root.appendingPathComponent("KeyboardActivity", isDirectory: true)
        self.id = id
    }

    public func refresh(now: Date = Date()) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(now).write(to: recordURL, options: .atomic)
    }

    public func end() throws {
        if FileManager.default.fileExists(atPath: recordURL.path) {
            try FileManager.default.removeItem(at: recordURL)
        }
    }

    public static func isActive(root: URL, now: Date = Date()) -> Bool {
        let directory = root.appendingPathComponent("KeyboardActivity", isDirectory: true)
        guard let records = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return false }
        return records.contains { url in
            guard let data = try? Data(contentsOf: url),
                let heartbeat = try? JSONDecoder().decode(Date.self, from: data)
            else { return false }
            let age = now.timeIntervalSince(heartbeat)
            return age >= 0 && age < lifetime
        }
    }

    private var recordURL: URL { root.appendingPathComponent(id).appendingPathExtension("json") }
}

@MainActor
public final class KeyboardActivityHeartbeat {
    private var activity: KeyboardActivity?
    private var task: Task<Void, Never>?

    public init() {}

    public func start(root: URL) {
        stop()
        let activity = KeyboardActivity(root: root)
        self.activity = activity
        task = Task {
            while !Task.isCancelled {
                do {
                    try activity.refresh()
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                } catch is CancellationError {
                    return
                } catch {
                    SharedLogger.log("Could not update keyboard activity: \(error)")
                    return
                }
            }
        }
    }

    public func stop() {
        task?.cancel()
        task = nil
        do { try activity?.end() } catch { SharedLogger.log("Could not clear keyboard activity: \(error)") }
        activity = nil
    }

    deinit { task?.cancel() }
}

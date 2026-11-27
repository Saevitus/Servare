import Darwin
import Foundation
import ServāreCore

nonisolated struct PendingClipboardEvent {
    private struct Event: Codable {
        let changeCount: Int
    }

    private let root: URL

    init() throws {
        if let group = SharedContainer.groupURL {
            root = group
        } else {
            root = try FileManager.default.url(
                for: .documentDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true)
        }
    }

    func record(changeCount: Int) throws {
        try withLock {
            let data = try JSONEncoder().encode(Event(changeCount: changeCount))
            try data.write(to: eventURL, options: .atomic)
        }
    }

    func consume(matching changeCount: Int) throws -> Bool {
        try withLock {
            guard FileManager.default.fileExists(atPath: eventURL.path) else { return false }
            let event = try JSONDecoder().decode(Event.self, from: Data(contentsOf: eventURL))
            // consume once, even if the clipboard has since changed
            try FileManager.default.removeItem(at: eventURL)
            return event.changeCount == changeCount
        }
    }

    private var eventURL: URL { root.appendingPathComponent("pending_clipboard_event.json") }

    private func withLock<Result>(_ operation: () throws -> Result) throws -> Result {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let lockURL = root.appendingPathComponent("pending_clipboard_event.lock")
        let descriptor = lockURL.path.withCString { Darwin.open($0, O_CREAT | O_RDWR, mode_t(0o600)) }
        guard descriptor >= 0 else { throw POSIXError(.EIO) }
        defer { Darwin.close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw POSIXError(.EIO) }
        defer { flock(descriptor, LOCK_UN) }
        return try operation()
    }
}

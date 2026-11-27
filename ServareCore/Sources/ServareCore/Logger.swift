import Darwin
import Foundation

public struct SharedLogger {
    private static let sizeLimit = 1_048_576
    private static var logURL: URL? {
        SharedContainer.groupURL?.appendingPathComponent("debug_logs.txt")
    }

    public static func log(_ message: String) {
        guard let url = logURL else { return }
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let data = Data("[\(timestamp)] \(message)\n".utf8)
        withLock(url: url) {
            if !FileManager.default.fileExists(atPath: url.path) {
                try data.write(to: url, options: .atomic)
                return
            }
            let handle = try FileHandle(forUpdating: url)
            defer { try? handle.close() }
            let size = try handle.seekToEnd()
            if size + UInt64(data.count) > UInt64(sizeLimit) {
                try handle.truncate(atOffset: 0)
                try handle.seek(toOffset: 0)
            }
            try handle.write(contentsOf: data.prefix(sizeLimit))
        }
    }

    public static func getLogs() -> String {
        guard let url = logURL else { return "Shared container not found." }
        var logs = "No logs found."
        withLock(url: url) { logs = try String(contentsOf: url, encoding: .utf8) }
        return logs
    }

    public static func clearLogs() {
        guard let url = logURL else { return }
        withLock(url: url) {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        }
    }

    private static func withLock(url: URL, _ operation: () throws -> Void) {
        let descriptor = url.appendingPathExtension("lock").path.withCString {
            Darwin.open($0, O_CREAT | O_RDWR, mode_t(0o600))
        }
        guard descriptor >= 0 else { return }
        defer { Darwin.close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { return }
        defer { flock(descriptor, LOCK_UN) }
        do { try operation() } catch { /* logging must not interrupt the caller */  }
    }
}

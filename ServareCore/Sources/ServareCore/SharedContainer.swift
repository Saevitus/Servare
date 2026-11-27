import Foundation

public struct SharedContainer {
    private static let groupIdentifiers = [
        "group.saevit.clip",
        "group.com.rileytestut.Clip.DBJ5TD59FK",
        "group.saevit.clip.DBJ5TD59FK",
        "group.com.rileytestut.Clip",
    ]

    private static var availableGroup: (identifier: String, url: URL)? {
        for identifier in groupIdentifiers {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) {
                return (identifier, url)
            }
        }
        return nil
    }

    public static var groupURL: URL? { availableGroup?.url }
    public static var suiteName: String? { availableGroup?.identifier ?? groupIdentifiers[0] }
}

#if canImport(Darwin)
import Darwin

public enum ClipboardCaptureRecord {
    private struct Record: Codable {
        let count: Int
        let bootSeconds: Int64
        let bootMicroseconds: Int64
    }

    private static func bootTime() -> timeval? {
        var boot = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0 else { return nil }
        return boot
    }

    public static func contains(_ count: Int) -> Bool {
        guard let root = SharedContainer.groupURL, let boot = bootTime(),
            let data = try? Data(contentsOf: root.appendingPathComponent("clipboard_capture.json")),
            let record = try? JSONDecoder().decode(Record.self, from: data)
        else { return false }
        return record.count == count && record.bootSeconds == Int64(boot.tv_sec)
            && record.bootMicroseconds == Int64(boot.tv_usec)
    }

    public static func markSaved(_ count: Int) {
        guard let root = SharedContainer.groupURL, let boot = bootTime() else { return }
        do {
            let record = Record(count: count, bootSeconds: Int64(boot.tv_sec),
                bootMicroseconds: Int64(boot.tv_usec))
            try JSONEncoder().encode(record).write(
                to: root.appendingPathComponent("clipboard_capture.json"), options: .atomic)
        } catch {
            SharedLogger.log("Could not record clipboard capture: \(error)")
        }
    }
}
#endif

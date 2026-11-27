import Foundation

public struct PersonalDictionary {
    private let defaults: UserDefaults
    private let key = "kbPersonalDictionary"

    public init(defaults: UserDefaults = UserDefaults(suiteName: SharedContainer.suiteName) ?? .standard) {
        self.defaults = defaults
    }

    public var words: [String] {
        (defaults.stringArray(forKey: key) ?? []).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public func contains(_ word: String) -> Bool {
        words.contains { Self.normalized($0) == Self.normalized(word) }
    }

    public func canAdd(_ word: String) -> Bool {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        return !word.isEmpty && word.count <= 100 && word.contains(where: \.isLetter)
            && !word.contains(where: \.isWhitespace) && !contains(word)
    }

    public func add(_ word: String) {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canAdd(word) else { return }
        defaults.set(words + [word], forKey: key)
    }

    public func remove(_ removed: [String]) {
        let keys = Set(removed.map(Self.normalized))
        defaults.set(words.filter { !keys.contains(Self.normalized($0)) }, forKey: key)
    }

    public static func normalized(_ word: String) -> String {
        word.precomposedStringWithCanonicalMapping.lowercased()
    }
}

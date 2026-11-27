import Observation
import SwiftUI

enum ClipboardShortcutAction: String, CaseIterable, Identifiable {
    case save, pause, clear

    var id: String { rawValue }

    var title: String {
        switch self {
        case .save: "Save Current Clipboard"
        case .pause: "Pause / Resume Capture"
        case .clear: "Clear History"
        }
    }

    var defaultKey: String {
        switch self {
        case .save: "s"
        case .pause: "p"
        case .clear: "k"
        }
    }
}

@MainActor
@Observable
final class MacKeybinds {
    var keys: [String: String] {
        didSet { UserDefaults.standard.set(keys, forKey: "menuShortcutKeys") }
    }
    var actionModifiers: String {
        didSet { UserDefaults.standard.set(actionModifiers, forKey: "menuActionModifiers") }
    }
    var quickCopyEnabled: Bool {
        didSet { UserDefaults.standard.set(quickCopyEnabled, forKey: "quickCopyEnabled") }
    }
    var quickCopyModifiers: String {
        didSet { UserDefaults.standard.set(quickCopyModifiers, forKey: "quickCopyModifiers") }
    }

    init() {
        let defaults = UserDefaults.standard
        keys = defaults.dictionary(forKey: "menuShortcutKeys") as? [String: String] ?? [:]
        actionModifiers = defaults.string(forKey: "menuActionModifiers") ?? "commandOption"
        quickCopyEnabled = defaults.object(forKey: "quickCopyEnabled") as? Bool ?? true
        quickCopyModifiers = defaults.string(forKey: "quickCopyModifiers") ?? "command"
    }

    func key(for action: ClipboardShortcutAction) -> String {
        keys[action.rawValue] ?? action.defaultKey
    }

    func setKey(_ key: String, for action: ClipboardShortcutAction) {
        keys[action.rawValue] = String(key.lowercased().filter(\.isLetter).prefix(1))
    }

    var hasDuplicates: Bool {
        let assigned = ClipboardShortcutAction.allCases.map { key(for: $0) }.filter { !$0.isEmpty }
        return Set(assigned).count != assigned.count
    }

    func shortcut(for action: ClipboardShortcutAction) -> KeyboardShortcut? {
        let key = key(for: action)
        guard let character = key.first, !hasDuplicates else { return nil }
        return KeyboardShortcut(KeyEquivalent(character), modifiers: modifiers(for: actionModifiers))
    }

    func quickCopyShortcut(number: Int) -> KeyboardShortcut? {
        guard quickCopyEnabled, let character = String(number).first else { return nil }
        return KeyboardShortcut(KeyEquivalent(character), modifiers: modifiers(for: quickCopyModifiers))
    }

    func quickCopyLabel(number: Int) -> String? {
        guard quickCopyEnabled else { return nil }
        let symbol: String
        switch quickCopyModifiers {
        case "option": symbol = "⌥"
        case "control": symbol = "⌃"
        default: symbol = "⌘"
        }
        return symbol + String(number)
    }

    private func modifiers(for value: String) -> EventModifiers {
        switch value {
        case "option": .option
        case "control": .control
        case "commandShift": [.command, .shift]
        case "controlOption": [.control, .option]
        case "commandOption": [.command, .option]
        default: .command
        }
    }

    func reset() {
        keys = [:]
        actionModifiers = "commandOption"
        quickCopyEnabled = true
        quickCopyModifiers = "command"
    }
}

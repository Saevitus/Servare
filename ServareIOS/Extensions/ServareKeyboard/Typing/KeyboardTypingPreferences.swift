import Foundation
import ServāreCore

enum Prefs {
    static var autoCaps: Bool { enabled("kbAutoCapitalization") }
    static var autocorrect: Bool { enabled("kbAutoCorrection") }
    static var smartPunctuation: Bool { enabled("kbSmartPunctuation") }
    static var keyPreview: Bool { enabled("kbCharacterPreview") }
    static var haptics: Bool { enabled("kbHapticFeedback", default: false) }
    static var sound: Bool { enabled("kbSound", default: false) }
    static var predictions: Bool { enabled("kbPredictiveText") }
    static var spelling: Bool { enabled("kbCheckSpelling") }
    static var capsLock: Bool { enabled("kbCapsLock") }
    static var periodShortcut: Bool { enabled("kbPeriodShortcut") }
    static var math: Bool { enabled("kbMathResults") }

    private static func enabled(_ key: String, default fallback: Bool = true) -> Bool {
        let prefs = UserDefaults(suiteName: SharedContainer.suiteName)
        return prefs?.object(forKey: key) as? Bool ?? fallback
    }
}

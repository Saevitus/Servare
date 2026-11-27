import KeyboardKit

final class TypingBehavior: StandardKeyboardBehavior {
    override func preferredKeyboardCase(after gesture: Keyboard.Gesture, on action: KeyboardAction)
        -> Keyboard.KeyboardCase
    {
        if !Prefs.autoCaps {
            switch action {
            case .shift, .capsLock:
                break
            default:
                let current = keyboardContext.keyboardCase
                if gesture == .release || gesture == .repeatPress {
                    return current == .capsLocked ? .capsLocked : .lowercased
                }
                return current
            }
        }
        return super.preferredKeyboardCase(after: gesture, on: action)
    }
}

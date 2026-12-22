public enum KeyboardCharacterPreview {
    public static var usesKeyboardKitPopup: Bool {
        // keyboardkit's key pop-ups can produce invalid layer bounds on ios 27.2 and 27.3
        if #available(iOS 27.2, *) { return false }
        return true
    }
}

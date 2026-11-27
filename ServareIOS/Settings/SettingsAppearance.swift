import ServāreCore
import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case servare = "saevitus"
    case dark, grey, cream, light, custom

    var id: String { rawValue }

    var name: String {
        switch self {
        case .servare: "Servāre"
        case .dark: "Dark"
        case .grey: "Grey"
        case .cream: "Cream"
        case .light: "Light"
        case .custom: "Custom"
        }
    }

    var colorScheme: ColorScheme { self == .dark ? .dark : .light }

    var palette: SettingsPalette {
        switch self {
        case .servare:
            SettingsPalette(background: 0xB9D8AC, card: 0xF4F8EF, primary: 0x20331E,
                            secondary: 0x40533B, accent: 0x315B2A)
        case .dark:
            SettingsPalette(background: 0x121416, card: 0x222629, primary: 0xF1F3F4,
                            secondary: 0xB2BCC2, accent: 0x9BCBEE)
        case .grey:
            SettingsPalette(background: 0xD5D8DB, card: 0xECEEF0, primary: 0x30383D,
                            secondary: 0x566168, accent: 0x465F76)
        case .cream, .custom:
            SettingsPalette(background: 0xFAF4E5, card: 0xF2ECDf, primary: 0x435155,
                            secondary: 0x626B69, accent: 0xCB4B16)
        case .light:
            SettingsPalette(background: 0xF4F5F7, card: 0xFFFFFF, primary: 0x20262C,
                            secondary: 0x58636D, accent: 0x235DB0)
        }
    }
}

struct SettingsPalette: Equatable {
    let background: Color
    let card: Color
    let primary: Color
    let secondary: Color
    let accent: Color

    init(background: UInt32, card: UInt32, primary: UInt32, secondary: UInt32, accent: UInt32) {
        func color(_ hex: UInt32) -> Color {
            Color(red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255)
        }
        self.background = color(background)
        self.card = color(card)
        self.primary = color(primary)
        self.secondary = color(secondary)
        self.accent = color(accent)
    }
}

extension EnvironmentValues {
    @Entry var appPalette = AppTheme.servare.palette
}

struct SettingsAppearance: ViewModifier {
    @AppStorage("appTheme", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var selectedTheme = AppTheme.servare.rawValue

    @AppStorage("customThemeBackground", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var customBackground = "FAF4E5"
    @AppStorage("customThemeForeground", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var customForeground = "435155"
    @AppStorage("customThemeAccent", store: UserDefaults(suiteName: SharedContainer.suiteName))
    private var customAccent = "CB4B16"

    private var palette: SettingsPalette {
        guard theme == .custom else { return theme.palette }
        let background = UInt32(customBackground, radix: 16) ?? 0xFAF4E5
        let foreground = UInt32(customForeground, radix: 16) ?? 0x435155
        return SettingsPalette(
            background: background, card: background, primary: foreground,
            secondary: foreground, accent: UInt32(customAccent, radix: 16) ?? 0xCB4B16)
    }

    private var colorScheme: ColorScheme {
        guard theme == .custom else { return theme.colorScheme }
        let hex = UInt32(customBackground, radix: 16) ?? 0xFAF4E5
        let brightness = Double((hex >> 16) & 255) * 0.2126
            + Double((hex >> 8) & 255) * 0.7152 + Double(hex & 255) * 0.0722
        return brightness < 128 ? .dark : .light
    }

    private var theme: AppTheme { AppTheme(rawValue: selectedTheme) ?? .servare }

    func body(content: Content) -> some View {
        content
            .environment(\.appPalette, palette)
            .preferredColorScheme(colorScheme)
            .foregroundStyle(palette.primary)
            .tint(palette.accent)
            .toolbarColorScheme(colorScheme, for: .navigationBar)
            .toolbarBackground(palette.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

struct CustomThemeColorField: View {
    let title: String
    @AppStorage private var savedHex: String
    @State private var draft = ""

    init(title: String, key: String, fallback: String) {
        self.title = title
        _savedHex = AppStorage(wrappedValue: fallback, key,
                              store: UserDefaults(suiteName: SharedContainer.suiteName))
    }

    private var normalizedHex: String? {
        var value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard (value.count == 3 || value.count == 6),
              value.unicodeScalars.allSatisfy({ "0123456789abcdefABCDEF".unicodeScalars.contains($0) })
        else { return nil }
        if value.count == 3 { value = value.map { "\($0)\($0)" }.joined() }
        return value.uppercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                TextField("#RRGGBB", text: $draft)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .frame(maxWidth: 150)
                    .accessibilityLabel("\(title) hex colour")
            }
            if normalizedHex == nil {
                Text("Enter 3 or 6 hexadecimal digits, with an optional #.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { draft = "#" + savedHex }
        .onChange(of: draft) { _, _ in
            if let hex = normalizedHex { savedHex = hex }
        }
    }
}

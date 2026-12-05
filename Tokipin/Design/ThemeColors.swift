import SwiftUI
import Observation

/// The four colour themes of UX v0.10 (native-spec/v0.10/themes.json, proposals/themes.md).
/// All four are dark; the app never follows the system light/dark mode.
/// Cases are in the picker's order: the default, 달밤, first (UX v0.13 `theme.order`).
enum ThemeKey: String, CaseIterable, Identifiable {
    case moon
    case cocoa
    case sage
    case ink

    var id: String { rawValue }

    /// The default for a new install, an existing user with nothing saved, and any unknown value.
    /// 달밤 since UX v0.13 (was 코코아); a saved key, cocoa included, stays.
    static let fallback: ThemeKey = .moon

    /// UX v0.10 `themeStored`: the theme for a value read from the device's settings.
    static func stored(_ value: Any?) -> ThemeKey {
        (value as? String).flatMap(ThemeKey.init(rawValue:)) ?? fallback
    }

    var displayName: String {
        switch self {
        case .cocoa: String(localized: "코코아")
        case .moon: String(localized: "달밤")
        case .sage: String(localized: "세이지")
        case .ink: String(localized: "먹")
        }
    }

    var colors: ThemeColors {
        switch self {
        case .cocoa: .cocoa
        case .moon: .moon
        case .sage: .sage
        case .ink: .ink
        }
    }
}

/// One value per colour role (UX v0.10 §1). Screens use `Palette`, which reads the applied theme.
struct ThemeColors {
    let backgroundTop: Color
    let backgroundMiddle: Color
    let backgroundBottom: Color
    let surfaceCard: Color
    let surfaceSheet: Color
    let surfaceSheetRow: Color
    let surfaceEmpty: Color
    let glassFill: Color
    let glassBorder: Color
    let textPrimary: Color
    let textSecondary: Color
    let textMuted: Color
    let accentFill: Color
    let accentOn: Color
    let lineDivider: Color
    let lineCardBorder: Color
    let dangerFill: Color
    let dangerSoft: Color
    let dangerText: Color
    let rabbitLight: Color
    let rabbitDark: Color
    let rabbitEye: Color
}

extension ThemeColors {
    static let cocoa = ThemeColors(
        backgroundTop: Color(hex: 0x3A2E2C),
        backgroundMiddle: Color(hex: 0x2B2221),
        backgroundBottom: Color(hex: 0x33262B),
        surfaceCard: Color(hex: 0x1C1615),
        surfaceSheet: Color(hex: 0x3A2D2B),
        surfaceSheetRow: Color(hex: 0x4A3A37),
        surfaceEmpty: Color(hex: 0xFFFFFF, opacity: 0.08),
        glassFill: Color(hex: 0x8A6E66, opacity: 0.18),
        glassBorder: Color(hex: 0xF0D8C8, opacity: 0.6),
        textPrimary: Color(hex: 0xF7EFE6),
        textSecondary: Color(hex: 0xD9C8BC),
        textMuted: Color(hex: 0xA8968B),
        accentFill: Color(hex: 0xF4B89C),
        accentOn: Color(hex: 0x46251A),
        lineDivider: Color(hex: 0xF0D8C8, opacity: 0.16),
        lineCardBorder: Color(hex: 0xF0D8C8, opacity: 0.18),
        dangerFill: Color(hex: 0x8C4840),
        dangerSoft: Color(hex: 0x4A2C28),
        dangerText: Color(hex: 0xF6BBAA),
        rabbitLight: Color(hex: 0xEFE1D4),
        rabbitDark: Color(hex: 0xC2A896),
        rabbitEye: Color(hex: 0x1C1311)
    )
    static let moon = ThemeColors(
        backgroundTop: Color(hex: 0x232C44),
        backgroundMiddle: Color(hex: 0x181E30),
        backgroundBottom: Color(hex: 0x251F33),
        surfaceCard: Color(hex: 0x101522),
        surfaceSheet: Color(hex: 0x1E2538),
        surfaceSheetRow: Color(hex: 0x2A3350),
        surfaceEmpty: Color(hex: 0xFFFFFF, opacity: 0.08),
        glassFill: Color(hex: 0x6A78A0, opacity: 0.18),
        glassBorder: Color(hex: 0xC8D2F0, opacity: 0.63),
        textPrimary: Color(hex: 0xF5F2E8),
        textSecondary: Color(hex: 0xBFC8DC),
        textMuted: Color(hex: 0x8F99B2),
        accentFill: Color(hex: 0xF3D58C),
        accentOn: Color(hex: 0x3B2F0E),
        lineDivider: Color(hex: 0xC8D2F0, opacity: 0.16),
        lineCardBorder: Color(hex: 0xC8D2F0, opacity: 0.18),
        dangerFill: Color(hex: 0x8A4650),
        dangerSoft: Color(hex: 0x43293A),
        dangerText: Color(hex: 0xF4B8B8),
        rabbitLight: Color(hex: 0xDDE2F0),
        rabbitDark: Color(hex: 0x8E9BC0),
        rabbitEye: Color(hex: 0x111728)
    )
    static let sage = ThemeColors(
        backgroundTop: Color(hex: 0x3D4A50),
        backgroundMiddle: Color(hex: 0x333D37),
        backgroundBottom: Color(hex: 0x473F3B),
        surfaceCard: Color(hex: 0x252C29),
        surfaceSheet: Color(hex: 0x2E3833),
        surfaceSheetRow: Color(hex: 0x3A4640),
        surfaceEmpty: Color(hex: 0xFFFFFF, opacity: 0.1),
        glassFill: Color(hex: 0x64716A, opacity: 0.18),
        glassBorder: Color(hex: 0xD2DAD1, opacity: 0.63),
        textPrimary: Color(hex: 0xF3F3EC),
        textSecondary: Color(hex: 0xC3CDC5),
        textMuted: Color(hex: 0x9AA59D),
        accentFill: Color(hex: 0xBBD2F2),
        accentOn: Color(hex: 0x263746),
        lineDivider: Color(hex: 0xD2DAD1, opacity: 0.18),
        lineCardBorder: Color(hex: 0xD2DAD1, opacity: 0.2),
        dangerFill: Color(hex: 0x7E4A45),
        dangerSoft: Color(hex: 0x4A3632),
        dangerText: Color(hex: 0xF0B8AE),
        rabbitLight: Color(hex: 0xDCE3D6),
        rabbitDark: Color(hex: 0x9FAE9A),
        rabbitEye: Color(hex: 0x1B231E)
    )
    static let ink = ThemeColors(
        backgroundTop: Color(hex: 0x242527),
        backgroundMiddle: Color(hex: 0x1A1B1C),
        backgroundBottom: Color(hex: 0x201E1D),
        surfaceCard: Color(hex: 0x101112),
        surfaceSheet: Color(hex: 0x262729),
        surfaceSheetRow: Color(hex: 0x333437),
        surfaceEmpty: Color(hex: 0xFFFFFF, opacity: 0.07),
        glassFill: Color(hex: 0x808080, opacity: 0.18),
        glassBorder: Color(hex: 0xFFFFFF, opacity: 0.5),
        textPrimary: Color(hex: 0xF3F3EC),
        textSecondary: Color(hex: 0xC4C6C4),
        textMuted: Color(hex: 0x949694),
        accentFill: Color(hex: 0xEDEDE6),
        accentOn: Color(hex: 0x1C1D1E),
        lineDivider: Color(hex: 0xFFFFFF, opacity: 0.14),
        lineCardBorder: Color(hex: 0xFFFFFF, opacity: 0.16),
        dangerFill: Color(hex: 0x7E4744),
        dangerSoft: Color(hex: 0x3A2A29),
        dangerText: Color(hex: 0xF0B8AE),
        rabbitLight: Color(hex: 0xE6E6E0),
        rabbitDark: Color(hex: 0xA4A5A1),
        rabbitEye: Color(hex: 0x101011)
    )
}

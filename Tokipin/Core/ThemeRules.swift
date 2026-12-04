import CoreGraphics

/// Port of native-spec/v0.10/theme.cjs (`themePick`, `themePicker`; `themeStored` is
/// `ThemeKey.stored`, `rabbitStyle` is `RabbitStyle`). Pinned by `ThemeSpecTests`.
enum ThemeRules {
    /// Colours cross-fade for this long when the theme changes; at once with Reduce Motion.
    static let crossfadeMs = 200

    struct Pick: Equatable {
        let theme: ThemeKey
        let changed: Bool
        /// The selection haptic, when haptics are on and the theme changed.
        let haptic: Bool
        let crossfadeMs: Int
    }

    /// Tapping the preview `tapped` while `current` is applied.
    static func pick(current: ThemeKey, tapped: ThemeKey, haptics: Bool, reduceMotion: Bool) -> Pick {
        guard tapped != current else { return Pick(theme: current, changed: false, haptic: false, crossfadeMs: 0) }
        return Pick(theme: tapped, changed: true, haptic: haptics, crossfadeMs: reduceMotion ? 0 : crossfadeMs)
    }

    /// The picker inside the settings sheet (Figma 727:696, UX v0.10 `theme.picker`).
    enum Picker {
        static let sidePadding: CGFloat = 24
        static let columnGap: CGFloat = 16
        static let rowGap: CGFloat = 24
        static let tileHeight: CGFloat = 124
        static let tileRadius: CGFloat = 16
        static let border: CGFloat = 1
        static let selectedBorder: CGFloat = 2.5
        static let nameGap: CGFloat = 10
        static let nameInset: CGFloat = 2
        static let checkSize: CGFloat = 22
        static let checkGap: CGFloat = 8
    }

    struct PickerLayout: Equatable {
        let columns: Int
        let tileWidth: CGFloat
    }

    /// Two previews per row while the widest theme name (measured in the picker's name font at
    /// the current text size) and the check fit under one; else one per row.
    static func pickerLayout(sheetWidth: CGFloat, widestName: CGFloat) -> PickerLayout {
        let p = Picker.self
        let content = sheetWidth - 2 * p.sidePadding
        let half = (content - p.columnGap) / 2
        let needed = widestName + 2 * p.nameInset + p.checkGap + p.checkSize
        return needed <= half
            ? PickerLayout(columns: 2, tileWidth: round3(half))
            : PickerLayout(columns: 1, tileWidth: round3(content))
    }

    private static func round3(_ value: CGFloat) -> CGFloat { (value * 1000).rounded() / 1000 }
}

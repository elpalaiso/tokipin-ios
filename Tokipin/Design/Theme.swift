import SwiftUI
import UIKit
import CoreText

/// The applied colour theme (UX v0.10). Saved on the device under `storageKey`, like the
/// haptics setting; never in the records export. `Palette` reads it, so a view that uses a
/// `Palette` colour in its body is redrawn when the theme changes.
@Observable
final class ThemeState {
    static let storageKey = "theme"
    static let shared = ThemeState()

    private(set) var key: ThemeKey
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        key = ThemeKey.stored(defaults.object(forKey: Self.storageKey))
    }

    var colors: ThemeColors { key.colors }

    /// UX v0.10 `themePick`: applies `theme` at once. Returns false (and does nothing) when it is
    /// already applied. The caller animates the change (`ThemePick.crossfade`) and plays the haptic.
    @discardableResult
    func apply(_ theme: ThemeKey) -> Bool {
        guard theme != key else { return false }
        key = theme
        defaults.set(theme.rawValue, forKey: Self.storageKey)
        return true
    }
}

/// The colour roles of UX v0.10 §1, in the applied theme. Screens use these names, never values.
/// Black scrims and shadows are the only colours outside the roles (they darken whatever is under).
enum Palette {
    static var backgroundTop: Color { ThemeState.shared.colors.backgroundTop }
    static var backgroundMiddle: Color { ThemeState.shared.colors.backgroundMiddle }
    static var backgroundBottom: Color { ThemeState.shared.colors.backgroundBottom }
    static var surfaceCard: Color { ThemeState.shared.colors.surfaceCard }
    static var surfaceSheet: Color { ThemeState.shared.colors.surfaceSheet }
    static var surfaceSheetRow: Color { ThemeState.shared.colors.surfaceSheetRow }
    static var surfaceEmpty: Color { ThemeState.shared.colors.surfaceEmpty }
    static var glassFill: Color { ThemeState.shared.colors.glassFill }
    static var glassBorder: Color { ThemeState.shared.colors.glassBorder }
    static var textPrimary: Color { ThemeState.shared.colors.textPrimary }
    static var textSecondary: Color { ThemeState.shared.colors.textSecondary }
    static var textMuted: Color { ThemeState.shared.colors.textMuted }
    static var accentFill: Color { ThemeState.shared.colors.accentFill }
    static var accentOn: Color { ThemeState.shared.colors.accentOn }
    static var lineDivider: Color { ThemeState.shared.colors.lineDivider }
    static var lineCardBorder: Color { ThemeState.shared.colors.lineCardBorder }
    static var dangerFill: Color { ThemeState.shared.colors.dangerFill }
    static var dangerSoft: Color { ThemeState.shared.colors.dangerSoft }
    static var dangerText: Color { ThemeState.shared.colors.dangerText }
    static var rabbitLight: Color { ThemeState.shared.colors.rabbitLight }
    static var rabbitDark: Color { ThemeState.shared.colors.rabbitDark }
    static var rabbitEye: Color { ThemeState.shared.colors.rabbitEye }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// DM Sans for Latin and numbers, falling back to Noto Sans KR for Hangul.
enum BrandFont {
    private static let wghtAxis = 0x77676874 // 'wght'
    private static let opszAxis = 0x6F70737A // 'opsz'

    static func register() {
        for name in ["DMSans", "NotoSansKR"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// How far text follows the system text size.
    enum Scaling {
        /// The editor's date picker sheet: grows up to `limitCategory` and no further, so its fixed
        /// grid holds. The other calendars follow every size since UX v0.9 (large text stage 3);
        /// the picker stays limited until it is checked on a device.
        case limited
        /// Everything else that is not a bar: records, sheets and their buttons, search, settings.
        /// Follows every system size; the automatic screen checks (`LayoutAuditTests`) cover it.
        case full
        /// The bars at the top and bottom of a screen (headers, the bottom buttons, the editor's
        /// tool bar, the time panel's buttons): the design size at every system text size, so the
        /// bars keep their frame and what grows is the content between them (UX v0.6 §1). Their
        /// buttons show the Large Content Viewer instead.
        case fixed
        /// A bar in a pane with room (UX v0.6 §1, `ScreenChrome.barTextScale`): grows like
        /// `.limited` but is never smaller than the design size.
        case barGrowing
    }

    /// The scaling of a bar's text in a pane of this width: fixed in a narrow pane, growing up to
    /// the limit where the pane has room.
    static func barScaling(paneWidth: CGFloat) -> Scaling {
        ScreenChrome.barTextGrows(paneWidth: paneWidth) ? .barGrowing : .fixed
    }

    /// A length tied to a bar's text (the editor date capsule's width) under that scaling.
    static func barValue(_ value: CGFloat, scaling: Scaling, for typeSize: DynamicTypeSize, relativeTo style: UIFont.TextStyle = .body) -> CGFloat {
        scaling == .barGrowing ? max(value, limitedValue(value, for: typeSize, relativeTo: style)) : value
    }

    /// The largest size `.limited` text grows to: the last step before the accessibility sizes.
    static let limitCategory: UIContentSizeCategory = .extraExtraExtraLarge

    private static let limitTraits = UITraitCollection(preferredContentSizeCategory: limitCategory)

    /// A length that grows with the text size as `.limited` text does (a capsule sized for its label).
    static func limitedValue(_ value: CGFloat, for typeSize: DynamicTypeSize, relativeTo style: UIFont.TextStyle = .body) -> CGFloat {
        let category = UIContentSizeCategory(min(typeSize, DynamicTypeSize(limitCategory) ?? .xxxLarge))
        return UIFontMetrics(forTextStyle: style)
            .scaledValue(for: value, compatibleWith: UITraitCollection(preferredContentSizeCategory: category))
    }

    private struct FontKey: Hashable {
        let size: CGFloat
        let weight: Font.Weight
        let style: UIFont.TextStyle
        let scaling: Scaling
        let category: UIContentSizeCategory
    }
    nonisolated(unsafe) private static var fonts: [FontKey: UIFont] = [:]
    private static let fontsLock = NSLock()

    /// Every text asks for its font on each render (a month screen has a few hundred), and building
    /// one from the variable font's descriptor took about 0.05 ms, so each size is made once per
    /// text size. Calls without traits follow the current traits and are not kept.
    static func uiFont(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: UIFont.TextStyle = .body,
                       scaling: Scaling = .full, compatibleWith traits: UITraitCollection? = nil) -> UIFont {
        guard let traits else { return makeFont(size, weight, relativeTo: style, scaling: scaling, compatibleWith: nil) }
        let key = FontKey(size: size, weight: weight, style: style, scaling: scaling, category: traits.preferredContentSizeCategory)
        fontsLock.lock()
        defer { fontsLock.unlock() }
        if let font = fonts[key] { return font }
        let font = makeFont(size, weight, relativeTo: style, scaling: scaling, compatibleWith: traits)
        fonts[key] = font
        return font
    }

    private static func makeFont(_ size: CGFloat, _ weight: Font.Weight, relativeTo style: UIFont.TextStyle,
                                 scaling: Scaling, compatibleWith traits: UITraitCollection?) -> UIFont {
        let w = numericWeight(weight)
        let noto = UIFontDescriptor(fontAttributes: [
            .name: "NotoSansKR-Thin",
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wghtAxis: w]
        ])
        let dm = UIFontDescriptor(fontAttributes: [
            .name: "DMSans-9ptRegular",
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wghtAxis: w, opszAxis: min(max(size, 9), 40)],
            .cascadeList: [noto]
        ])
        let font = UIFont(descriptor: dm, size: size)
        // Fall back to the system font if the bundled fonts are missing.
        let base = font.familyName == "DM Sans" ? font : UIFont.systemFont(ofSize: size, weight: uiWeight(weight))
        let metrics = UIFontMetrics(forTextStyle: style)
        switch scaling {
        case .fixed:
            return base
        case .full:
            return metrics.scaledFont(for: base, compatibleWith: traits)
        case .limited:
            return metrics.scaledFont(for: base, maximumPointSize: metrics.scaledValue(for: size, compatibleWith: limitTraits), compatibleWith: traits)
        case .barGrowing:
            let scaled = metrics.scaledFont(for: base, maximumPointSize: metrics.scaledValue(for: size, compatibleWith: limitTraits), compatibleWith: traits)
            return scaled.pointSize < size ? base : scaled
        }
    }

    private static func numericWeight(_ weight: Font.Weight) -> CGFloat {
        switch weight {
        case .light: 300
        case .medium: 500
        case .semibold: 600
        case .bold: 700
        default: 400
        }
    }

    private static func uiWeight(_ weight: Font.Weight) -> UIFont.Weight {
        switch weight {
        case .light: .light
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        default: .regular
        }
    }
}

/// Sets a brand font that follows the system text size while the app runs: the font is a fixed
/// `UIFont` made for one text size, so it is made again from the view's own `dynamicTypeSize`.
private struct BrandFontModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    let size: CGFloat
    let weight: Font.Weight
    let style: UIFont.TextStyle
    let scaling: BrandFont.Scaling

    #if DEBUG
    let source: String
    #endif

    func body(content: Content) -> some View {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        let font = content.font(Font(BrandFont.uiFont(size, weight, relativeTo: style, scaling: scaling, compatibleWith: traits)))
        #if DEBUG
        if LayoutAudit.isRecording { font.modifier(LayoutProbe(source: source)) } else { font }
        #else
        font
        #endif
    }
}

extension View {
    /// The brand font at `size`. Text follows every system text size unless `scaling` says
    /// otherwise; only the date picker's calendar is `.limited` (UX v0.9 §1).
    func brandFont(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: UIFont.TextStyle = .body,
                   scaling: BrandFont.Scaling = .full, fileID: StaticString = #fileID, line: UInt = #line) -> some View {
        #if DEBUG
        modifier(BrandFontModifier(size: size, weight: weight, style: style, scaling: scaling, source: "\(fileID):\(line)"))
        #else
        modifier(BrandFontModifier(size: size, weight: weight, style: style, scaling: scaling))
        #endif
    }
}

extension EnvironmentValues {
    /// How the text of the bars in this pane scales; set once per pane by `barPane()`.
    @Entry var barTextScaling: BrandFont.Scaling = .fixed
}

/// Measures the pane it is applied to and tells its bars whether their text may grow (UX v0.6 §1:
/// a pane of 480 or more). The pane is the whole window in one pane, one side in two panes.
private struct BarPane: ViewModifier {
    @State private var width: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .environment(\.barTextScaling, BrandFont.barScaling(paneWidth: width))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

extension View {
    func barPane() -> some View { modifier(BarPane()) }
}

/// Widest a single column may be; wider windows centre it and the backdrop fills the rest
/// (UX v0.4 §2, same as Android `CONTENT_MAX_WIDTH`).
enum ContentColumn {
    static let maxWidth: CGFloat = 640
}

extension View {
    /// Caps the view at the single-column width and centres it in whatever it is given.
    func contentColumn() -> some View {
        frame(maxWidth: ContentColumn.maxWidth).frame(maxWidth: .infinity)
    }
}

/// Full-screen backdrop shared by every screen.
struct BrandBackground: View {
    var body: some View {
        LinearGradient(stops: [
            .init(color: Palette.backgroundTop, location: 0),
            .init(color: Palette.backgroundMiddle, location: 0.45),
            .init(color: Palette.backgroundBottom, location: 1)
        ], startPoint: .topTrailing, endPoint: .bottomLeading)
        .ignoresSafeArea()
    }
}

/// "유리에는 얇은 빛을": calm surface cards with a thin light edge.
struct GlassCard: ViewModifier {
    var cornerRadius: CGFloat = 18
    var fill: Color = Palette.surfaceCard.opacity(0.82)

    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Palette.lineCardBorder, Palette.lineCardBorder.opacity(0.25)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 18, fill: Color = Palette.surfaceCard.opacity(0.82)) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius, fill: fill))
    }
}

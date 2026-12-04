import SwiftUI
import UIKit
import CoreText

/// 세이지 차콜 palette from the Figma "Tone & manner" page.
enum Palette {
    static let canvas = Color(hex: 0x39453D)
    static let surface = Color(hex: 0x252C29)
    static let primary = Color(hex: 0xF3F3EC)
    static let secondary = Color(hex: 0xC3CDC5)
    static let focus = Color(hex: 0xBBD2F2)
    static let onFocus = Color(hex: 0x263746)
    static let muted = Color(hex: 0xC3CDC5).opacity(0.62)
    static let line = Color.white.opacity(0.09)
    static let danger = Color(hex: 0x8A4B45)
    /// Mascot green used for the peek rabbit on the empty home.
    static let rabbit = Color(hex: 0x9DB18F)

    // Background gradient: slate at the top, warm charcoal at the bottom. (Sampled from Figma screens.)
    static let backgroundTop = Color(hex: 0x3D4A50)
    static let backgroundMid = Color(hex: 0x333D37)
    static let backgroundBottom = Color(hex: 0x473F3B)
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
        /// The calendars (year, month, the week rail, the date picker) and the month rail: grows up
        /// to `limitCategory` and no further, so their fixed grids hold. A temporary guard that
        /// stage 3 lifts (tokipin `native-spec/proposals/calendar-large-text.md`).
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

    static func uiFont(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: UIFont.TextStyle = .body,
                       scaling: Scaling = .full, compatibleWith traits: UITraitCollection? = nil) -> UIFont {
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
    /// otherwise; only the calendars and the month rail are `.limited` (UX v0.6 §1, stage 2).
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
            .init(color: Palette.backgroundMid, location: 0.45),
            .init(color: Palette.backgroundBottom, location: 1)
        ], startPoint: .topTrailing, endPoint: .bottomLeading)
        .ignoresSafeArea()
    }
}

/// "유리에는 얇은 빛을": calm surface cards with a thin light edge.
struct GlassCard: ViewModifier {
    var cornerRadius: CGFloat = 18
    var fill: Color = Palette.surface.opacity(0.82)

    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.04)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            )
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 18, fill: Color = Palette.surface.opacity(0.82)) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius, fill: fill))
    }
}

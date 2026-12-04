import SwiftUI

/// Figma 07 · iOS 구현 "공용 글래스 버튼" (534:2727): controls that float over the calendar and
/// lists use one glass surface with a light edge; the calendar and lists themselves stay plain.
/// iOS 26 and later draw the system glass (which already turns opaque with 투명도 줄이기 and
/// keeps its press feedback); earlier systems draw the Figma `dark` material.
enum GlassTone {
    /// Dark glass with light text: header tools, 오늘, +, sheets' buttons.
    case regular
    /// Accent fill with dark text: the one confirming action of a screen (첫 기록 남기기, 메일로 보내기).
    case accent
    /// Dark glass with warning-coloured text: 삭제.
    case destructive

    var foreground: Color {
        switch self {
        case .regular: Palette.textPrimary
        case .accent: Palette.accentOn
        case .destructive: Palette.dangerText
        }
    }

    fileprivate var tint: Color {
        switch self {
        case .regular, .destructive: Palette.glassFill
        case .accent: Palette.accentFill
        }
    }
}

private struct GlassSurface<S: InsettableShape>: ViewModifier {
    let tone: GlassTone
    let shape: S
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(interactive ? .regular.tint(tone.tint).interactive() : .regular.tint(tone.tint), in: shape)
        } else {
            content
                .background(fallbackFill, in: shape)
                .overlay(shape.strokeBorder(edge, lineWidth: 1))
                .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
        }
    }

    /// Figma `dark` / `accent` / `opaque` materials in the theme's roles (UX v0.10 §1): the
    /// sheet surface under `glass.fill`, lighter at the top left like the system glass.
    private var fallbackFill: AnyShapeStyle {
        if reduceTransparency {
            return AnyShapeStyle(tone == .accent ? Palette.accentFill : Palette.surfaceSheetRow)
        }
        switch tone {
        case .accent:
            return AnyShapeStyle(Palette.accentFill)
        case .regular, .destructive:
            return AnyShapeStyle(LinearGradient(stops: [
                .init(color: Palette.surfaceSheetRow.opacity(0.85), location: 0),
                .init(color: Palette.surfaceSheet.opacity(0.75), location: 0.6),
                .init(color: Palette.surfaceSheetRow.opacity(0.7), location: 1)
            ], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    /// `glass.border` at the light corners, fading in between.
    private var edge: LinearGradient {
        LinearGradient(stops: [
            .init(color: Palette.glassBorder, location: 0),
            .init(color: Palette.glassBorder.opacity(0.45), location: 0.38),
            .init(color: Palette.glassBorder.opacity(0.3), location: 0.75),
            .init(color: Palette.glassBorder.opacity(0.85), location: 1)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Press feedback for a glass control drawn by a custom `ButtonStyle`. The system glass (iOS 26)
/// shows its own; the fallback material has none, so it dims like a plain button does.
private struct GlassPressed: ViewModifier {
    let pressed: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content
        } else {
            content.opacity(pressed ? 0.6 : 1)
        }
    }
}

extension View {
    func glassPressed(_ pressed: Bool) -> some View { modifier(GlassPressed(pressed: pressed)) }

    /// The shared glass surface behind a floating control.
    func glassSurface<S: InsettableShape>(_ tone: GlassTone = .regular, in shape: S, interactive: Bool = true) -> some View {
        modifier(GlassSurface(tone: tone, shape: shape, interactive: interactive))
    }
}

/// Glass capsule with a label (오늘, 다음, 시작, 취소, 실행 취소, 메일로 보내기 …). 44pt high.
struct GlassCapsuleButton: View {
    let title: LocalizedStringKey
    var systemImage: String?
    var tone: GlassTone = .regular
    /// Stretches to the available width (sheet actions).
    var fullWidth = false
    /// The label's design size; sheet actions such as 계속 use 16.
    var fontSize: CGFloat = 15
    /// Overrides the tone's text colour (e.g. the delete sheet's quieter 취소).
    var foreground: Color?
    /// 44 by default; sheet actions such as 메일로 보내기 / 주소 복사 are 52.
    var minHeight: CGFloat = 44
    /// A button of a top or bottom bar: its label keeps the design size (UX v0.6 §1) and it shows
    /// the Large Content Viewer.
    var bar = false
    let action: () -> Void
    @Environment(\.barTextScaling) private var barScaling

    var body: some View {
        if bar { button.accessibilityShowsLargeContentViewer() } else { button }
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 15, weight: .regular)).accessibilityHidden(true) }
                Text(title).brandFont(bar ? 15 : fontSize, .medium, scaling: bar ? barScaling : .full).multilineTextAlignment(.center)
            }
            .foregroundStyle(foreground ?? tone.foreground)
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: minHeight)
            .contentShape(Capsule())
            .glassSurface(tone, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Round 44pt glass control (‹, ✓, …, ×) and the 54pt bottom + / pencil.
struct GlassCircleButton<Label: View>: View {
    let accessibilityLabel: LocalizedStringKey
    var size: CGFloat = 44
    var tone: GlassTone = .regular
    /// Selected state (e.g. the open tool): the focus fill instead of glass.
    var highlighted = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .frame(width: size * 0.45, height: size * 0.45)
                .foregroundStyle(highlighted ? Palette.accentOn : tone.foreground)
                .frame(width: size, height: size)
                .background { if highlighted { Circle().fill(Palette.accentFill) } }
                .contentShape(Circle())
                .glassSurface(tone, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        // Icon-only bar buttons do not grow with the text size; a long press shows them large.
        .accessibilityShowsLargeContentViewer {
            VStack { label(); Text(accessibilityLabel) }
        }
    }
}

/// Several 44pt tools sharing one glass capsule (일간: 보기 · 검색 · 설정 · …).
struct GlassToolGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 0) { content() }
            .padding(.horizontal, 4)
            .glassSurface(.regular, in: Capsule(), interactive: false)
    }
}

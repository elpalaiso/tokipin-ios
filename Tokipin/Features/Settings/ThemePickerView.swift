import SwiftUI
import UIKit

/// 테마 (UX v0.10 §2, Figma 727:696): four previews inside the settings sheet. A tap applies the
/// theme at once, to this sheet and the screen behind it; there is no confirm button. ‹ or the
/// system back returns to 설정.
struct ThemePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(Haptics.enabledKey) private var hapticsEnabled = true
    @State private var sheetWidth: CGFloat = 0
    private let theme = ThemeState.shared
    private typealias P = ThemeRules.Picker

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 20, weight: .regular))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, -14)
                    .accessibilityLabel("설정으로")
                    Text("테마").brandFont(24, .semibold, scaling: .full).accessibilityAddTraits(.isHeader)
                }
                .frame(minHeight: 44, alignment: .leading)
                .padding(.top, 24)
                .padding(.bottom, 20)

                grid
            }
            .padding(.horizontal, P.sidePadding)
            .padding(.bottom, 30)
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(Palette.textPrimary)
        .background(Palette.surfaceSheet.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { sheetWidth = $0 }
    }

    private var layout: ThemeRules.PickerLayout {
        ThemeRules.pickerLayout(sheetWidth: sheetWidth, widestName: widestName)
    }

    /// The widest theme name in the selected (heavier) name font at the current text size.
    private var widestName: CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        let font = BrandFont.uiFont(15, .medium, scaling: .full, compatibleWith: traits)
        return ThemeKey.allCases.map { ($0.displayName as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }.max() ?? 0
    }

    private var grid: some View {
        let columns = layout.columns
        let rows = stride(from: 0, to: ThemeKey.allCases.count, by: columns).map { Array(ThemeKey.allCases[$0..<min($0 + columns, ThemeKey.allCases.count)]) }
        return VStack(alignment: .leading, spacing: P.rowGap) {
            ForEach(rows, id: \.first) { row in
                HStack(alignment: .top, spacing: P.columnGap) {
                    ForEach(row) { key in tile(key).frame(maxWidth: .infinity) }
                    if row.count < columns { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func tile(_ key: ThemeKey) -> some View {
        let selected = theme.key == key
        let colors = key.colors
        return Button { select(key) } label: {
            VStack(alignment: .leading, spacing: P.nameGap) {
                ThemePreview(colors: colors)
                    .frame(height: P.tileHeight)
                    .overlay {
                        RoundedRectangle(cornerRadius: P.tileRadius, style: .continuous)
                            .strokeBorder(selected ? colors.accentFill : Palette.lineCardBorder,
                                          lineWidth: selected ? P.selectedBorder : P.border)
                    }
                HStack(alignment: .center, spacing: P.checkGap) {
                    Text(verbatim: key.displayName)
                        .brandFont(15, selected ? .medium : .regular, scaling: .full)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(colors.accentOn)
                            .frame(width: P.checkSize, height: P.checkSize)
                            .background(colors.accentFill, in: Circle())
                    }
                }
                .frame(minHeight: P.checkSize)
                .padding(.horizontal, P.nameInset)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: key.displayName))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("theme.\(key.rawValue)")
    }

    private func select(_ key: ThemeKey) {
        let pick = ThemeRules.pick(current: theme.key, tapped: key, haptics: hapticsEnabled, reduceMotion: reduceMotion)
        guard pick.changed else { return }
        if pick.haptic { Haptics.tick() }
        withAnimation(pick.crossfadeMs > 0 ? .easeInOut(duration: Double(pick.crossfadeMs) / 1000) : nil) {
            theme.apply(pick.theme)
        }
    }
}

/// One preview: the theme's backdrop, its accent dot, a record card and the rabbit, always in
/// that theme's own colours whatever theme is applied.
struct ThemePreview: View {
    let colors: ThemeColors

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ThemeRules.Picker.tileRadius, style: .continuous)
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [
                .init(color: colors.backgroundTop, location: 0),
                .init(color: colors.backgroundMiddle, location: 0.45),
                .init(color: colors.backgroundBottom, location: 1)
            ], startPoint: .topTrailing, endPoint: .bottomLeading)
            Circle().fill(colors.accentFill).frame(width: 22, height: 22).offset(x: 14, y: 14)
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(colors.surfaceCard)
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(colors.lineCardBorder, lineWidth: 1))
                .overlay(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 2.5).fill(colors.textPrimary).frame(width: 46, height: 5).offset(x: 10, y: 13)
                }
                .frame(width: 84, height: 30)
                .offset(x: 14, y: 48)
            GlassRabbit(colors: colors)
                .frame(width: 68.5, height: 51.6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .clipShape(shape)
        .accessibilityHidden(true)
    }
}

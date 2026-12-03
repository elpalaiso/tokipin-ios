import SwiftUI

/// Round 44pt glass control (back, check, more): Figma 07 공용 글래스 버튼.
struct CircleIconButton<Label: View>: View {
    let accessibilityLabel: LocalizedStringKey
    var size: CGFloat = 44
    var highlighted = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        GlassCircleButton(accessibilityLabel: accessibilityLabel, size: size, highlighted: highlighted, action: action, label: label)
    }
}

/// Plain 44pt icon used in the explore header (search, view menu). In a row short of room the
/// slot gets narrower, down to 36, before the tools take a second row (UX v0.6 §4); the height and
/// the icon stay.
struct HeaderIcon: View {
    static let minWidth: CGFloat = 36
    let systemName: String
    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 19, weight: .regular))
            .foregroundStyle(Palette.primary)
            .frame(minWidth: Self.minWidth, idealWidth: 44, maxWidth: 44, minHeight: 44, maxHeight: 44)
            .contentShape(Rectangle())
            .accessibilityShowsLargeContentViewer { Image(systemName: systemName) }
    }
}

struct KindIcon: View {
    let kind: ItemKind
    var size: CGFloat = 18
    var color: Color = Palette.secondary

    var body: some View {
        Image(kind.iconName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}

/// Bottom toast with an undo action ("항목을 삭제했어요." + 실행 취소 glass capsule).
struct UndoToast: View {
    let message: String
    var actionTitle: LocalizedStringKey = "실행 취소"
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.brand(14))
                .foregroundStyle(Palette.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            GlassCapsuleButton(title: actionTitle, action: action)
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Color(hex: 0x223029, opacity: 0.94), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Glass capsule "오늘" at the bottom of explore screens.
struct FloatingCapsuleButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        GlassCapsuleButton(title: title, bar: true, action: action)
    }
}

/// Round 54pt glass "+" (or pencil) at the bottom of explore screens.
struct FloatingAddButton: View {
    var systemImage = "plus"
    var accessibilityLabel: LocalizedStringKey = "기록 추가"
    let action: () -> Void

    var body: some View {
        GlassCircleButton(accessibilityLabel: accessibilityLabel, size: 54, action: action) {
            Image(systemName: systemImage)
                .resizable()
                .scaledToFit()
                .fontWeight(.light)
                .padding(systemImage == "plus" ? 1 : 3)
        }
    }
}

/// Glass capsule for a screen's own action ("첫 기록 남기기" in accent, "다시 시도").
struct OutlineCapsuleButton: View {
    let title: LocalizedStringKey
    var systemImage: String?
    var tone: GlassTone = .regular
    let action: () -> Void

    var body: some View {
        GlassCapsuleButton(title: title, systemImage: systemImage, tone: tone, action: action)
    }
}

/// Shared empty state for an empty 일간 day and an empty 기록한 날 month (Figma 211:2990):
/// a 172×120 group — the peek rabbit (90×90) behind a 172×69 glass card that hides the lower face.
/// Width is 44% of the page (max 172), centred, with its centre at 30% of the height between the
/// date/month rail and the bottom buttons. Decoration only; VoiceOver reads `label` once.
struct EmptyRecordArt: View {
    let label: String

    static func size(forPageWidth width: CGFloat) -> CGSize {
        let w = min((width * 0.44).rounded(), 172)
        return CGSize(width: w, height: (w * 120 / 172).rounded())
    }

    /// Vertical centre at 30% of the free height, kept inside 8pt margins on short screens.
    static func centerY(forHeight height: CGFloat, artHeight: CGFloat) -> CGFloat {
        let margin: CGFloat = 8
        let low = artHeight / 2 + margin, high = height - artHeight / 2 - margin
        guard high > low else { return height / 2 }
        return min(max(height * 0.3, low), high)
    }

    var body: some View {
        GeometryReader { geometry in
            let size = Self.size(forPageWidth: geometry.size.width)
            art(scale: size.width / 172)
                .frame(width: size.width, height: size.height)
                .position(x: geometry.size.width / 2,
                          y: Self.centerY(forHeight: geometry.size.height, artHeight: size.height))
        }
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    private func art(scale s: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            // Above the card: ears and eyes only.
            Image("PeekRabbit")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(LinearGradient(colors: [Color(hex: 0xD9E4C8), Palette.rabbit],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 90 * s, height: 90 * s)
                .offset(x: 72 * s, y: -28 * s)
                .frame(width: 172 * s, height: 52 * s, alignment: .topLeading)
                .clipped()
            RoundedRectangle(cornerRadius: 14 * s, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x5A6B62, opacity: 0.85), Color(hex: 0x2E3934, opacity: 0.9)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 14 * s, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                .frame(width: 172 * s, height: 69 * s)
                .offset(y: 51 * s)
        }
        .frame(width: 172 * s, height: 120 * s, alignment: .topLeading)
    }
}

enum EmptyStateText {
    static var day: String { String(localized: "이날 남긴 기록이 없어요.") }

    /// "12월에 남긴 기록이 없어요." with the month named in the app's language.
    static func month(_ month: MonthKey) -> String {
        let formatter = DateFormatter()
        formatter.locale = TimeRules.displayLocale
        formatter.setLocalizedDateFormatFromTemplate("MMMM")
        let name = formatter.string(from: month.firstDay.date)
        return String(localized: "\(name)에 남긴 기록이 없어요.")
    }
}

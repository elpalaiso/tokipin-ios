import SwiftUI
import UIKit

/// The calendars at large text sizes (UX v0.9, port of ../tokipin/native-spec/v0.9/calendar-text.cjs).
/// Every switch is decided by measured width: the views measure their own text at the current size
/// and pass the widths in.
enum CalendarText {
    // MARK: Constants (JSON `calendarText`)

    static let recordedDot: CGFloat = 6
    static let otherDot: CGFloat = 2.5
    static let otherDotOpacity: Double = 0.35
    static let cellSidePadding: CGFloat = 2
    static let previewSample = "가나"
    static let weekRailCounts = [7, 5, 3]
    static let weekRailCircleGap: CGFloat = 2
    static let weekRailCircleMin: CGFloat = 34
    static let weekRailCirclePadding: CGFloat = 6
    static let monthRailCapsulePadding = CGSize(width: 24, height: 6)
    static let monthRailSlotGap: CGFloat = 12
    static let monthRailMaxShare: CGFloat = 3

    private static func fit(_ room: CGFloat, _ needed: CGFloat) -> CGFloat {
        needed <= room ? 1 : (room / needed * 1000).rounded() / 1000
    }

    // MARK: Year view (Y-C)

    enum MiniDays: String { case numbers, dots }

    static func miniMonthDays(cellWidth: CGFloat, numberWidth: CGFloat) -> MiniDays {
        numberWidth <= cellWidth ? .numbers : .dots
    }

    // MARK: Month view (M-A)

    enum CellContent: String { case none, preview, count }

    struct MonthCell: Equatable {
        var content: CellContent
        var numberScale: CGFloat
        var countScale: CGFloat?
    }

    static func monthCell(columnWidth: CGFloat, numberWidth: CGFloat, previewWidth: CGFloat,
                          itemCount: Int, countWidth: CGFloat = 0) -> MonthCell {
        let inner = columnWidth - 2 * cellSidePadding
        let content: CellContent = itemCount == 0 ? .none : previewWidth <= inner ? .preview : .count
        return MonthCell(content: content, numberScale: fit(inner, numberWidth),
                         countScale: content == .count ? fit(inner, countWidth) : nil)
    }

    enum WeekdayNames: String { case short, veryShort }

    static func monthWeekdays(columnWidth: CGFloat, shortWidth: CGFloat, veryShortWidth: CGFloat) -> (names: WeekdayNames, scale: CGFloat) {
        shortWidth <= columnWidth ? (.short, 1) : (.veryShort, fit(columnWidth, veryShortWidth))
    }

    // MARK: Week rail (W-B)

    struct WeekRail: Equatable {
        var visible: Int
        var circle: CGFloat
        var first: DayKey
        var last: DayKey { first.adding(days: visible - 1) }
        /// Days one rail page moves.
        var step: Int { visible }
    }

    static func weekRail(railWidth: CGFloat, numberHeight: CGFloat, weekdayWidth: CGFloat,
                         selected: DayKey, weekStart: DayKey) -> WeekRail {
        let circle = max(weekRailCircleMin, numberHeight.rounded(.up) + weekRailCirclePadding)
        let slot = max(circle, weekdayWidth) + weekRailCircleGap
        let visible = weekRailCounts.first { CGFloat($0) * slot <= railWidth } ?? weekRailCounts.last!
        let first = visible == 7 ? weekStart : selected.adding(days: -(visible - 1) / 2)
        return WeekRail(visible: visible, circle: circle, first: first)
    }

    // MARK: Month rail (R-A)

    static func monthRail(railWidth: CGFloat, numberWidth: CGFloat, numberHeight: CGFloat) -> (capsule: CGSize, slot: CGFloat) {
        let base = ScreenChrome.monthRailCapsule
        let capsule = CGSize(width: max(base.width, numberWidth.rounded(.up) + monthRailCapsulePadding.width),
                             height: max(base.height, numberHeight.rounded(.up) + monthRailCapsulePadding.height))
        let slot = max(min(capsule.width + monthRailSlotGap, (railWidth / monthRailMaxShare).rounded(.down)), capsule.width)
        return (capsule, slot)
    }

    // MARK: Measuring

    static func traits(_ typeSize: DynamicTypeSize) -> UITraitCollection {
        UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
    }

    /// The brand font at `size` grown for `typeSize` (every size, no limit).
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular, _ typeSize: DynamicTypeSize) -> UIFont {
        BrandFont.uiFont(size, weight, scaling: .full, compatibleWith: traits(typeSize))
    }

    /// Measured widths, kept: the month grid measures its number and preview fonts for every month
    /// it draws, and the same few texts in the same few fonts come back on every scroll.
    private struct Measured: Hashable { let text: String; let font: UIFont }
    nonisolated(unsafe) private static var widths: [Measured: CGFloat] = [:]
    private static let widthsLock = NSLock()

    static func width(_ text: String, _ font: UIFont) -> CGFloat {
        let key = Measured(text: text, font: font)
        widthsLock.lock()
        defer { widthsLock.unlock() }
        if let width = widths[key] { return width }
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        widths[key] = width
        return width
    }

    /// The widest of `texts` in `font`.
    static func widest(_ texts: [String], _ font: UIFont) -> CGFloat {
        texts.map { width($0, font) }.max() ?? 0
    }

    /// The widest day number, 10–31.
    static func widestDayNumber(_ font: UIFont) -> CGFloat {
        widest((10...31).map(String.init), font)
    }
}

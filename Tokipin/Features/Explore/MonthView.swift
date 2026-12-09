import SwiftUI

/// 월간 달력: every day of every month, scrolling vertically with native momentum.
/// The weekday row stays fixed; each month number sits outside its card above the 1st.
struct MonthView: View {
    @Environment(RecordStore.self) private var store
    @Environment(AppModel.self) private var app
    @Environment(\.shownLevel) private var shownLevel
    @Environment(\.paneRole) private var paneRole
    @Environment(SampleTour.self) private var tour: SampleTour?
    @State private var gestureOrigin: CGFloat?
    @State private var visibleMonth: MonthKey?
    @State private var didInitialScroll = false
    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            weekdays
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
            .accessibilityHidden(true)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 18) {
                        ForEach(sections, id: \.id) { section in
                            switch section {
                            case .month(let month):
                                MonthGrid(month: month).id(month)
                            case .gap(let first, let last):
                                FoldRow(label: MonthKey.rangeLabel(first, last),
                                        spoken: String(localized: "\(first.spokenLabel)부터 \(last.spokenLabel)까지 기록 없는 \(CalendarRange.monthCount(first, last))개월"),
                                        expanded: app.expandedMonthGaps.contains(first)) {
                                    toggle(first)
                                }
                                .id(section.id)
                            }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .hiddenWithLayer()
                }
                .onScrollPhaseChange { _, phase, context in
                    // Two panes: while a finger moves the calendar (or it coasts), the day pane does
                    // not move it (§4). Programmatic scrolls (reveal) do not count.
                    if paneRole == .calendar { app.calendarScrolling = phase == .interacting || phase == .decelerating }
                    guard let tour, tour.guided, tour.cue == .monthScroll, (shownLevel ?? app.level) == .month else { return }
                    if phase == .interacting { gestureOrigin = context.geometry.contentOffset.y }
                    if phase == .idle { gestureOrigin = nil }
                }
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, offset in
                    if let gestureOrigin, abs(offset - gestureOrigin) > 18 {
                        tour?.scrolledMonth()
                        self.gestureOrigin = nil
                    }
                }
                .scrollIndicators(.hidden)
                .scrollPosition(id: $visibleMonth, anchor: .top)
                .onAppear {
                    guard !didInitialScroll else { return }
                    didInitialScroll = true
                    openGap(for: app.focusedMonth)
                    // The position binding owns where the list starts: a `scrollTo` this early can
                    // come before the list has its size and be dropped, leaving the list at its first
                    // month (0.2.1, when the first frame stopped building the other levels).
                    let month = clamped(app.focusedMonth)
                    visibleMonth = month
                    proxy.scrollTo(month, anchor: .top)
                }
                .onChange(of: app.reveal) { _, request in
                    guard let request, (shownLevel ?? app.level) == .month else { return }
                    // Entering a folded month on purpose opens its period first.
                    let month = clamped(request.day.monthKey)
                    openGap(for: month)
                    Task { @MainActor in
                        withAnimation(.easeOut(duration: InteractionRules.commitDuration)) {
                            // The position binding carries the move: a `scrollTo` alone into a month
                            // far from the ones laid out did nothing, so 오늘 from years back needed
                            // several taps. `scrollTo` then places it at the requested height.
                            visibleMonth = month
                            proxy.scrollTo(month, anchor: UnitPoint(x: 0.5, y: request.anchorY ?? 0))
                        }
                    }
                }
            }
        }
        .onChange(of: visibleMonth) { _, month in
            // Scrolling only changes the visible period; the selected day stays (UX v0.1 §2).
            if let month, (shownLevel ?? app.level) == .month { app.focusedMonth = month }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// The weekday row (UX v0.9 §3): the short names while they fit a column, then the shortest,
    /// which shrink only if even they do not fit.
    private var weekdays: some View {
        let column = max(0, width - 32) / 7
        let font = CalendarText.font(12, .regular, typeSize)
        let short = DayKey.orderedWeekdaySymbols()
        let veryShort = DayKey.orderedVeryShortWeekdaySymbols()
        let rule = CalendarText.monthWeekdays(columnWidth: column, shortWidth: CalendarText.widest(short, font),
                                              veryShortWidth: CalendarText.widest(veryShort, font))
        let names = rule.names == .short ? short : veryShort
        return HStack(spacing: 0) {
            ForEach(Array(names.enumerated()), id: \.offset) { _, symbol in
                Group {
                    if rule.scale < 1 {
                        Text(symbol).brandFont(font.pointSize * rule.scale, scaling: .fixed)
                    } else {
                        Text(symbol).brandFont(12)
                    }
                }
                .foregroundStyle(Palette.textSecondary)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var recordedMonths: Set<MonthKey> { store.recordedMonths }

    /// From the first explorable month to this month; long empty periods folded.
    private var sections: [CalendarRange.MonthSection] {
        CalendarRange.monthSections(today: app.today, recordedMonths: recordedMonths, expanded: app.expandedMonthGaps)
    }

    private func clamped(_ month: MonthKey) -> MonthKey {
        let first = CalendarRange.firstMonth(today: app.today, earliestRecord: store.earliestDay)
        return min(max(month, first), CalendarRange.lastMonth(today: app.today))
    }

    private func openGap(for month: MonthKey) {
        if let gap = CalendarRange.gap(containing: month, today: app.today, recordedMonths: recordedMonths) {
            app.expandedMonthGaps.insert(gap)
        }
    }

    private func toggle(_ gap: MonthKey) {
        withAnimation(.easeOut(duration: InteractionRules.commitDuration)) {
            if app.expandedMonthGaps.contains(gap) { app.expandedMonthGaps.remove(gap) } else { app.expandedMonthGaps.insert(gap) }
        }
    }
}

/// One row standing in for a folded empty period ("2017.06 – 2023.03 ⌄"). Tap opens it in place;
/// the same row stays above the opened months to fold them again.
struct FoldRow: View {
    let label: String
    let spoken: String
    let expanded: Bool
    let action: () -> Void
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        Button {
            action()
            // Keep VoiceOver on the row after it opens or folds.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { focused = true }
        } label: {
            HStack {
                Text(verbatim: label)
                    .brandFont(14)
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .glassCard(cornerRadius: 14, fill: Palette.surfaceCard.opacity(0.7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityValue(expanded ? Text("펼침") : Text("접힘"))
        .accessibilityHint(expanded ? Text("두 번 탭해 접어요.") : Text("두 번 탭해 펼쳐요."))
        .accessibilityFocused($focused)
    }
}

/// What a month cell shows: up to three fragments in entry order, then "+N".
enum MonthCellPreview {
    static let maxFragments = 3

    static func fragments(_ items: [RecordItem]) -> (shown: [RecordItem], overflow: String?) {
        let shown = Array(items.prefix(maxFragments))
        let rest = items.count - shown.count
        return (shown, rest > 0 ? "+\(rest)" : nil)
    }
}

struct MonthGrid: View {
    @Environment(SampleTour.self) private var tour: SampleTour?
    @Environment(RecordStore.self) private var store
    @Environment(AppModel.self) private var app
    let month: MonthKey
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0

    /// What every cell of this month measures against (UX v0.9 §3), measured once per month.
    private struct Measure {
        var column: CGFloat
        var number: UIFont
        var numberWidth: CGFloat
        var preview: UIFont
        var previewWidth: CGFloat
    }

    var body: some View {
        let firstColumn = month.firstDay.column()
        let column = width / 7
        let number = CalendarText.font(14, .semibold, typeSize)
        let preview = CalendarText.font(9.5, .regular, typeSize)
        let measure = Measure(column: column, number: number, numberWidth: CalendarText.widestDayNumber(number),
                              preview: preview, previewWidth: CalendarText.width(CalendarText.previewSample, preview))
        let title = CalendarText.font(20, .medium, typeSize)
        let titleWidth = CalendarText.width("\(month.month)", title).rounded(.up)
        VStack(alignment: .leading, spacing: 6) {
            // Month number above the weekday column of the 1st, outside the card; a number wider
            // than its column moves in so it stays inside the row.
            Text("\(month.month)")
                .brandFont(20, .medium)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize()
                .padding(.leading, min(max(0, column * (CGFloat(firstColumn) + 0.5) - titleWidth / 2), max(0, width - titleWidth)))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(Text(verbatim: month.spokenLabel))
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(month.weeks().enumerated()), id: \.offset) { index, week in
                    if index > 0 { Rectangle().fill(Palette.lineDivider).frame(height: 1).padding(.horizontal, 8) }
                    HStack(spacing: 0) {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                            if let day {
                                cell(DayKey(year: month.year, month: month.month, day: day), measure)
                            } else {
                                Color.clear.frame(maxWidth: .infinity, minHeight: 96)
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 6)
            .glassCard(cornerRadius: 22, fill: Palette.surfaceCard.opacity(0.78))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
    }

    private func cell(_ day: DayKey, _ measure: Measure) -> some View {
        let items = store.items(on: day)
        let preview = MonthCellPreview.fragments(items)
        let selected = day == app.selectedDay
        let count = "\(items.count)"
        let rule = CalendarText.monthCell(columnWidth: measure.column, numberWidth: measure.numberWidth,
                                          previewWidth: measure.previewWidth, itemCount: items.count,
                                          countWidth: CalendarText.width(count, measure.preview) + 0.8 * measure.preview.pointSize)
        let weight: Font.Weight = items.isEmpty ? .regular : .semibold
        return Button {
            if let tour { tour.openCalendarDay(day) } else { app.openDay(day) }
        } label: {
            VStack(spacing: 3) {
                Group {
                    // The number grows only as far as its cell (numberScale).
                    if rule.numberScale < 1 {
                        Text("\(day.day)").brandFont(measure.number.pointSize * rule.numberScale, weight, scaling: .fixed)
                    } else {
                        Text("\(day.day)").brandFont(14, weight)
                    }
                }
                .foregroundStyle(selected ? Palette.accentFill : Palette.textPrimary)
                .padding(.top, 8)
                switch rule.content {
                case .none:
                    EmptyView()
                case .preview:
                    ForEach(preview.shown) { item in
                        Text(item.displayValue)
                            .brandFont(item.kind == .emoji ? 11 : 9.5)
                            .foregroundStyle(Palette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    if let overflow = preview.overflow {
                        Text(overflow)
                            .brandFont(9.5)
                            .foregroundStyle(Palette.textSecondary)
                    }
                case .count:
                    // How many moments, where two characters of a preview no longer fit.
                    let scale = rule.countScale ?? 1
                    Group {
                        if scale < 1 {
                            Text(verbatim: count).brandFont(measure.preview.pointSize * scale, scaling: .fixed)
                        } else {
                            Text(verbatim: count).brandFont(9.5)
                        }
                    }
                    .foregroundStyle(Palette.accentFill)
                    .padding(.horizontal, 0.4 * measure.preview.pointSize * scale)
                    .background(Palette.accentFill.opacity(0.14), in: Capsule())
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 96)
            .padding(.horizontal, 2)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Palette.accentFill.opacity(0.2))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.accentFill.opacity(0.45), lineWidth: 1))
                        .padding(3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .trialHighlight(tour?.guided == true && tour?.cue == .pickDay &&
                        month == app.focusedMonth && day == tour?.pickDay(in: month))
        .accessibilityIdentifier(tour == nil ? "" : "trial.monthCell.\(day.string)")
        .pinchTarget(.day(day), in: .month)
        .accessibilityLabel(items.isEmpty ? day.spokenLabel : "\(day.spokenLabel), \(items.map(\.displayValue).joined(separator: ", "))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

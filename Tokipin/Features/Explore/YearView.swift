import SwiftUI

/// 연간: years continue vertically, each with twelve small months.
struct YearView: View {
    @Environment(RecordStore.self) private var store
    @Environment(AppModel.self) private var app
    @Environment(\.shownLevel) private var shownLevel
    @Environment(\.paneRole) private var paneRole
    @State private var visibleYear: Int?
    @State private var didInitialScroll = false
    /// Width of the pane (or column) the year view is drawn in.
    @State private var paneWidth: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        content.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { paneWidth = $0 }
    }

    private var content: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(sections, id: \.id) { section in
                        switch section {
                        case .year(let year):
                            yearBlock(year).id(year)
                        case .gap(let first, let last):
                            FoldRow(label: first == last ? String(first) : "\(first) – \(last)",
                                    spoken: first == last ? String(localized: "\(MonthKey.spokenYear(first)), 기록 없는 해")
                                        : String(localized: "\(MonthKey.spokenYear(first))부터 \(MonthKey.spokenYear(last))까지 기록 없는 \(last - first + 1)년"),
                                    expanded: app.expandedYearGaps.contains(first)) {
                                withAnimation(.easeOut(duration: InteractionRules.commitDuration)) {
                                    if app.expandedYearGaps.contains(first) { app.expandedYearGaps.remove(first) } else { app.expandedYearGaps.insert(first) }
                                }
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
            .scrollIndicators(.hidden)
            .scrollPosition(id: $visibleYear, anchor: .top)
            .onScrollPhaseChange { _, phase in
                // Two panes: while a finger moves the calendar, the day pane does not move it (§4).
                if paneRole == .calendar { app.calendarScrolling = phase == .interacting || phase == .decelerating }
            }
            .onAppear {
                guard !didInitialScroll else { return }
                didInitialScroll = true
                openGap(for: app.focusedMonth.year)
                // Same as the month list: the position binding owns where the list starts.
                let year = clamped(app.focusedMonth.year)
                visibleYear = year
                proxy.scrollTo(year, anchor: .top)
            }
            .onChange(of: app.reveal) { _, request in
                guard let request, (shownLevel ?? app.level) == .year else { return }
                let year = clamped(request.day.year)
                openGap(for: year)
                Task { @MainActor in
                    withAnimation(.easeOut(duration: InteractionRules.commitDuration)) {
                        // As in the month list: the position binding carries a move to a far year.
                        visibleYear = year
                        proxy.scrollTo(year, anchor: .top)
                    }
                }
            }
            .onChange(of: visibleYear) { _, year in
                // Only the visible year changes while scrolling.
                if let year, (shownLevel ?? app.level) == .year, year != app.focusedMonth.year {
                    app.focusedMonth = MonthKey(year: year, month: app.focusedMonth.month)
                }
            }
        }
    }

    private var recordedYears: Set<Int> { store.recordedYears }

    private var sections: [CalendarRange.YearSection] {
        CalendarRange.yearSections(today: app.today, recordedYears: recordedYears,
                                   earliestRecord: store.earliestDay, expanded: app.expandedYearGaps)
    }

    private func clamped(_ year: Int) -> Int {
        let first = CalendarRange.firstMonth(today: app.today, earliestRecord: store.earliestDay).year
        return min(max(year, first), app.today.year)
    }

    private func openGap(for year: Int) {
        if let gap = CalendarRange.yearGaps(today: app.today, recordedYears: recordedYears, earliestRecord: store.earliestDay)
            .first(where: { year >= $0.first && year <= $0.last }) {
            app.expandedYearGaps.insert(gap.first)
        }
    }

    private func yearBlock(_ year: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // ③ Summary dot: this year holds at least one record. It adds to, never replaces,
            // the selected-month focus and the per-day dots below.
            HStack(alignment: .top, spacing: 5) {
                Text(String(year))
                    .brandFont(30, .medium)
                    .foregroundStyle(Palette.textPrimary)
                if recordedYears.contains(year) { SummaryDot(size: 6).padding(.top, 8) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(recordedYears.contains(year) ? Text("\(MonthKey.spokenYear(year)), 기록 있음") : Text(verbatim: MonthKey.spokenYear(year)))
            .accessibilityAddTraits(.isHeader)
            let days = miniDays
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 16) {
                ForEach(1...12, id: \.self) { month in
                    MiniMonth(month: MonthKey(year: year, month: month), days: days.mode, cell: days.cell)
                }
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 22, fill: Palette.surfaceCard.opacity(0.78))
    }

    /// Four months a row from a 560pt pane, three below (v0.4 §2), whatever the size class.
    private var columns: Int { Adaptive.yearColumns(paneWidth: paneWidth) }

    /// Numbers or dots for every small month (UX v0.9 §2): one day column of a tile against the
    /// widest day number at the current text size. Pane padding 16 and card padding 14 each side,
    /// 10 between tiles, 6 inside a tile.
    private var miniDays: (mode: CalendarText.MiniDays, cell: CGFloat) {
        let grid = max(0, paneWidth - 32 - 28)
        let tile = (grid - 10 * CGFloat(columns - 1)) / CGFloat(columns)
        let cell = max(0, tile - 12) / 7
        let number = CalendarText.widestDayNumber(CalendarText.font(MiniMonth.daySize, .bold, typeSize))
        return (CalendarText.miniMonthDays(cellWidth: cell, numberWidth: number), cell)
    }
}

/// Small dot next to a year or month title meaning "has records".
struct SummaryDot: View {
    var size: CGFloat = 4
    var body: some View {
        Circle().fill(Palette.accentFill).frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct MiniMonth: View {
    @Environment(RecordStore.self) private var store
    @Environment(AppModel.self) private var app
    let month: MonthKey
    var days: CalendarText.MiniDays = .numbers
    /// One day column, for the dots' square cells.
    var cell: CGFloat = 0

    static let daySize: CGFloat = 7

    var body: some View {
        let recorded = Set(store.days(in: month).map(\.day))
        let isFocused = month == app.selectedDay.monthKey
        let inRange = CalendarRange.contains(month, today: app.today, earliestRecord: store.earliestDay)
        Button {
            // Keep the selected day if it is in this month; otherwise its latest record or the 1st.
            let day = month == app.selectedDay.monthKey ? app.selectedDay
                : recorded.max().map { DayKey(year: month.year, month: month.month, day: $0) } ?? month.firstDay
            app.navigate(to: day, level: .month)
            app.focusedMonth = month
            app.requestReveal(day)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 3) {
                    Text("\(month.month)")
                        .brandFont(15, .medium)
                        .foregroundStyle(Palette.textPrimary)
                        // Last resort only: a name wider than its tile at the largest sizes.
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if !recorded.isEmpty { SummaryDot(size: 4).padding(.top, 5) }
                }
                if days == .dots {
                    dots(recorded: recorded)
                } else {
                Grid(horizontalSpacing: 0, verticalSpacing: 1) {
                    ForEach(Array(month.weeks().enumerated()), id: \.offset) { _, week in
                        GridRow {
                            ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                                Text(day.map(String.init) ?? "")
                                    .brandFont(Self.daySize, day.map { recorded.contains($0) } == true ? .bold : .regular)
                                    .foregroundStyle(day.map { recorded.contains($0) } == true ? Palette.textPrimary : Palette.textSecondary.opacity(0.75))
                                    .frame(maxWidth: .infinity)
                                    .overlay(alignment: .bottom) {
                                        if let day, recorded.contains(day) {
                                            Circle().fill(Palette.accentFill).frame(width: 2.5, height: 2.5).offset(y: 2.5)
                                        }
                                    }
                            }
                        }
                    }
                }
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background {
                if isFocused {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Palette.accentFill.opacity(0.2))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.accentFill.opacity(0.4), lineWidth: 1))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Before the first explorable month or after this month: dimmed and inactive.
        .disabled(!inRange)
        .opacity(inRange ? 1 : 0.35)
        .modifier(PinchTargetIf(enabled: inRange, target: .month(month)))
        .accessibilityLabel(inRange ? Text("\(month.spokenLabel), 기록한 날 \(recorded.count)일") : Text("\(month.spokenLabel), 범위 밖"))
        .accessibilityAddTraits(isFocused ? .isSelected : [])
    }
}

extension MiniMonth {
    /// Y-C (UX v0.9 §2): each day a square of the column width with a dot in its middle, larger
    /// and in Focus for a recorded day.
    func dots(recorded: Set<Int>) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(month.weeks().enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                        Group {
                            if let day {
                                if recorded.contains(day) {
                                    Circle().fill(Palette.accentFill)
                                        .frame(width: CalendarText.recordedDot, height: CalendarText.recordedDot)
                                } else {
                                    Circle().fill(Palette.textSecondary.opacity(CalendarText.otherDotOpacity))
                                        .frame(width: CalendarText.otherDot, height: CalendarText.otherDot)
                                }
                            } else {
                                Color.clear
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: max(cell, CalendarText.recordedDot))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct PinchTargetIf: ViewModifier {
    let enabled: Bool
    let target: PinchTarget
    func body(content: Content) -> some View {
        if enabled { content.pinchTarget(target, in: .year) } else { content }
    }
}

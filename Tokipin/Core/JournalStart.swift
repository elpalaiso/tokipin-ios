import Foundation

/// Native UX v0.7 · where the journal opens and which 기록한 날 card a month page shows first.
/// A port of ../tokipin/native-spec/v0.7/journal-start.cjs; the shared cases (groups launch,
/// recordedDaysOrder, recordedDaysEntry) run against it in NativeUXSpecTests.
enum JournalStart {
    struct Launch: Equatable {
        var level: ExploreLevel
        var selectedDay: DayKey
        var editorDay: DayKey?
        var focusedMonth: MonthKey { selectedDay.monthKey }
        /// The date the calendar scrolls into view.
        var revealDay: DayKey { selectedDay }
    }

    /// After a cold start or the sample tour's 시작: 월간 달력 on today. A kept draft selects its
    /// date and reopens the editor on top; the very first launch with no records opens today's editor.
    static func launch(today: DayKey, draftDay: DayKey?, firstLaunchEmpty: Bool) -> Launch {
        let selected = draftDay ?? today
        let editor = draftDay ?? (firstLaunchEmpty ? today : nil)
        return Launch(level: .month, selectedDay: selected, editorDay: editor)
    }

    /// The card a month page brings into view when it appears: the selected day if it is in that
    /// month, else today in today's month, else none (the page starts at the 1st). A day without a
    /// card goes to the month's nearest card, the earlier one at equal distance.
    /// `days` is the month's recorded days in ascending order.
    static func entryCard(month: MonthKey, today: DayKey, selectedDay: DayKey, days: [DayKey]) -> DayKey? {
        let target: DayKey
        if selectedDay.monthKey == month { target = selectedDay }
        else if today.monthKey == month { target = today }
        else { return nil }
        return nearest(to: target, in: days.filter { $0.monthKey == month })
    }

    /// The card for `day`, or the nearest one; on a tie the earlier.
    static func nearest(to day: DayKey, in days: [DayKey]) -> DayKey? {
        if days.contains(day) { return day }
        var best: DayKey?
        for candidate in days.sorted() {
            guard let current = best else { best = candidate; continue }
            if abs(candidate.distance(to: day)) < abs(current.distance(to: day)) { best = candidate }
        }
        return best
    }
}

private extension DayKey {
    /// Whole days from `self` to `other`.
    func distance(to other: DayKey) -> Int {
        DayKey.calendar.dateComponents([.day], from: date, to: other.date).day ?? 0
    }
}

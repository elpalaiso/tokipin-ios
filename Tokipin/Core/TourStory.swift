import CoreGraphics

/// Port of native-spec/v0.12/tour-story.cjs: the 이야기 step of the sample tour (proposal
/// story-guide-step.md option A, Figma 750:286). After `pickDay` opens a day, one more cue points at
/// the day's story (or the faint "이날의 이야기 쓰기" row); its 다음 brings the '내 기록 시작' sheet.
enum TourStory {
    static let highlightWidth: CGFloat = 2
    static let highlightRadius: CGFloat = 12
    /// Space between the story text and the highlight.
    static let storyInset: CGFloat = 8
    /// The faint row is highlighted at its tap area.
    static let promptWidth: CGFloat = 338
    /// Space kept below (and above) the highlight when the step scrolls it into view.
    static let revealMargin: CGFloat = 16

    enum Step: String { case story, end }

    /// `tourAfterPickDay`: a day without moments has no story row, so the tour ends as before.
    static func afterPickDay(itemCount: Int) -> Step { itemCount > 0 ? .story : .end }

    /// `tourPickDayNext`: the day 다음 on `pickDay` opens. `days` are the recorded days with whether
    /// each has a story.
    static func pickDayNext(month: MonthKey, today: DayKey, days: [(day: DayKey, story: Bool)]) -> (open: DayKey, storyDay: Bool) {
        let inMonth = days.filter { $0.day.monthKey == month }.sorted { $0.day < $1.day }
        if let last = inMonth.last(where: \.story) { return (last.day, true) }
        if let last = inMonth.last { return (last.day, false) }
        return (today.monthKey == month ? today : month.firstDay, false)
    }

    enum Target: String { case story, prompt }

    /// `tourStoryTarget`: what the highlight goes around (nil: no story row).
    static func target(itemCount: Int, hasStory: Bool) -> Target? {
        switch DayStory.entry(itemCount: itemCount, story: hasStory ? "x" : nil, draft: nil).row {
        case .none: nil
        case .story: .story
        case .prompt: .prompt
        }
    }

    enum Event: String { case next, leaveDay, tapStory, writerBack, writerCommit, otherDay }

    /// `tourStoryEvent`: 다음 and leaving 일간 end the tour; the writing screen opens only on a tap.
    static func event(_ event: Event) -> (step: Step, opensWriter: Bool) {
        switch event {
        case .next, .leaveDay: (.end, false)
        case .tapStory: (.story, true)
        case .writerBack, .writerCommit, .otherDay: (.story, false)
        }
    }

    /// `tourStoryReveal`: one scroll that brings the row into view with a margin, never pushing its
    /// top out of view. Positions in the scroll view's content coordinates.
    static func reveal(targetTop: CGFloat, targetBottom: CGFloat, viewTop: CGFloat, viewBottom: CGFloat,
                       reduceMotion: Bool) -> (scrollBy: CGFloat, animated: Bool) {
        let m = revealMargin
        let by = max(0, min(targetBottom + m - viewBottom, targetTop - m - viewTop))
        return (by, by > 0 && !reduceMotion)
    }
}

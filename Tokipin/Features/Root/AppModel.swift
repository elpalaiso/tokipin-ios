import SwiftUI
import Observation

/// Something a pinch can be anchored on: a date cell/card or a month in the year view.
enum PinchTarget: Hashable {
    case day(DayKey)
    case month(MonthKey)
}

/// The four explore levels, from least to most detail. Pinch moves along this order.
enum ExploreLevel: Int, CaseIterable, Identifiable {
    case year, month, records, day

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .day: String(localized: "level.day", defaultValue: "일간")
        case .records: String(localized: "level.records", defaultValue: "기록한 날")
        case .month: String(localized: "level.month", defaultValue: "월간 달력")
        case .year: String(localized: "level.year", defaultValue: "연간")
        }
    }

    var systemImage: String {
        switch self {
        case .day: "doc.plaintext"
        case .records: "square.grid.2x2"
        case .month: "calendar"
        case .year: "circle.grid.2x2"
        }
    }

    var zoomedIn: ExploreLevel? { ExploreLevel(rawValue: rawValue + 1) }
    var zoomedOut: ExploreLevel? { ExploreLevel(rawValue: rawValue - 1) }
}

/// Ask the active explore view to bring a date into view.
struct RevealRequest: Equatable {
    let id = UUID()
    let day: DayKey
    /// Where the date should sit vertically (0 top … 1 bottom); nil = view's default.
    var anchorY: CGFloat?
}

/// Navigation state shared by explore, search and the editor.
/// Selected day, visible period and each view's scroll position are kept apart (UX v0.1 §2).
@MainActor
@Observable
final class AppModel {
    /// The journal opens on 월간 달력 (UX v0.7 §1).
    private(set) var level: ExploreLevel = .month
    private(set) var selectedDay: DayKey = .today {
        didSet { if dayScroll?.day != selectedDay { dayScroll = nil } }
    }
    /// How far the selected day's page is scrolled, so the day view picks it up again when it moves
    /// between one column and the day pane (UX v0.4 §5). Another day starts at the top.
    @ObservationIgnored var dayScroll: (day: DayKey, y: CGFloat)?
    /// Month/year currently in view. Scrolling changes only this, never the selection.
    var focusedMonth: MonthKey = DayKey.today.monthKey
    var editorDay: DayKey?
    /// The open editor is the day's story, not its moments.
    var editorIsStory = false
    var editorFocusItem: UUID?
    /// False when the editor is opened with the pencil: existing items show, keyboard stays down.
    var editorStartsWithKeyboard = true
    var isSearching = false
    var searchQuery = ""
    /// Set when a day is opened from search; the header then offers "검색 결과".
    var searchHighlight: UUID?
    /// Explore level and day to restore when search closes.
    var searchReturn: (ExploreLevel, DayKey)?
    var isShowingSettings = false
    /// The open right-click menu, if any.
    var contextMenu: ContextMenuRequest?
    /// The one undo notice on screen (under the day pane in two panes, see ExploreView).
    var pendingUndo: PendingUndo?
    /// View that opened 일간; closing the day returns there.
    private(set) var dayReturnLevel: ExploreLevel = .month
    private(set) var reveal: RevealRequest?
    /// 기록한 날: the one committed month (header year, body page, rail centre).
    private(set) var recordsMonth: MonthKey = DayKey.today.monthKey
    /// True while two fingers pinch; pagers cancel any unsettled horizontal move.
    var isPinching = false
    /// The pane the current pinch is in (nil when none).
    var pinchingRole: PaneRole?
    /// The device's local date. Refreshed when the app becomes active or the day/time zone
    /// changes; never moves the selection by itself.
    var today: DayKey = .today
    /// Folded empty periods the person opened (first month / first year of each).
    var expandedMonthGaps: Set<MonthKey> = []
    var expandedYearGaps: Set<Int> = []
    /// On-screen frames (window coordinates) of dates and months, per level, for pinch anchoring.
    @ObservationIgnored var pinchFrames: [ExploreLevel: [PinchTarget: CGRect]] = [:]

    /// Native haptic call; tests swap it to count ticks.
    @ObservationIgnored var hapticSink: () -> Void = { Haptics.tick() }
    @ObservationIgnored var hapticsEnabled: () -> Bool = { Haptics.isEnabled }

    #if DEBUG
    /// Tests (PaneNavigationReplayTests): put the navigation state where a shared case starts.
    func setNavigationStateForTests(level: ExploreLevel, dayReturnLevel: ExploreLevel, selectedDay: DayKey, recordsMonth: MonthKey?) {
        self.level = level
        self.dayReturnLevel = dayReturnLevel
        self.selectedDay = selectedDay
        focusedMonth = selectedDay.monthKey
        if let recordsMonth { self.recordsMonth = recordsMonth }
    }
    #endif

    // MARK: Two panes (UX v0.4)

    /// Set by the window container while the window shows the calendar and day panes. The state is
    /// the one the single column uses; here `level == .day` only means the day pane was used last.
    var twoPane = false

    /// The level the calendar pane shows: `level`, or the level a day was opened from.
    var calendarLevel: ExploreLevel { Adaptive.calendarLevel(level, dayReturnLevel: dayReturnLevel) }

    /// Two panes: one action, with one tick only when the selected date, the calendar pane's level
    /// or the committed 기록한 날 month really changes (Adaptive.navigate).
    private func navigatePanes(to day: DayKey?, level newLevel: ExploreLevel?, haptic: Bool, keepRecordsMonth: Bool) -> Bool {
        let before = (day: selectedDay, calendar: calendarLevel, month: recordsMonth)
        // The calendar pane's title follows the month it actually shows (focusedMonth, set by its
        // scrolling), so a date change does not rewrite it here.
        if let day, day != selectedDay { selectedDay = day }
        if let newLevel {
            if newLevel == .day {
                if level != .day { dayReturnLevel = level; level = .day }
            } else if newLevel != level {
                if newLevel == .records, newLevel != calendarLevel, !keepRecordsMonth { recordsMonth = (day ?? selectedDay).monthKey }
                level = newLevel
            }
        }
        let changed = selectedDay != before.day || calendarLevel != before.calendar || recordsMonth != before.month
        let events: [InteractionRules.NavigationEvent] = changed ? [.selectedDateChanged] : []
        if haptic, InteractionRules.ticks(for: events, enabled: hapticsEnabled()) == 1 { hapticSink() }
        return changed
    }

    /// The calendar pane's content area in window coordinates (set by ExploreView in that role).
    @ObservationIgnored var calendarViewport: CGRect = .zero
    /// True while the calendar pane's list is dragged or decelerating (set by its scroll views).
    @ObservationIgnored var calendarScrolling = false

    /// Two panes: after the day pane changed the date, the calendar pane brings it into view without
    /// a tick, moving only as much as needed (v0.4 §4): nothing when the date (the card in 기록한 날)
    /// is already visible; in 기록한 날 a month change only to a listed month, and within the same
    /// month nothing when the date has no card.
    func followInCalendar(listedMonths: [MonthKey], dayHasRecords: Bool = true) {
        // Not while a finger moves the calendar (or it is still coasting); the request is dropped.
        guard twoPane, !calendarScrolling else { return }
        let shown = calendarLevel
        if shown == .records {
            let month = selectedDay.monthKey
            if month != recordsMonth {
                if listedMonths.contains(month) {
                    commitRecordsMonth(month, haptic: false)
                    if dayHasRecords { requestReveal(selectedDay) }
                }
                return
            }
            guard dayHasRecords else { return }
        }
        let target: PinchTarget = shown == .year ? .month(selectedDay.monthKey) : .day(selectedDay)
        if let frame = pinchFrames[shown]?[target], calendarViewport.contains(frame) { return }
        requestReveal(selectedDay)
    }

    /// The one path every navigation takes. Changes the date and/or level together and
    /// requests at most one selection tick, only if something really changed.
    @discardableResult
    func navigate(to day: DayKey? = nil, level newLevel: ExploreLevel? = nil, haptic: Bool = true,
                  keepRecordsMonth: Bool = false) -> Bool {
        if twoPane { return navigatePanes(to: day, level: newLevel, haptic: haptic, keepRecordsMonth: keepRecordsMonth) }
        let dayChanged = day.map { $0 != selectedDay } ?? false
        let levelChanged = newLevel.map { $0 != level } ?? false
        // Entering 기록한 날 opens the selected (or anchored) day's month; closing a day keeps it.
        if newLevel == .records, levelChanged, !keepRecordsMonth {
            recordsMonth = (day ?? selectedDay).monthKey
        }
        if let day, dayChanged {
            selectedDay = day
            focusedMonth = day.monthKey
        }
        if let newLevel, levelChanged {
            if newLevel == .day { dayReturnLevel = level }
            level = newLevel
        }
        let events: [InteractionRules.NavigationEvent] = (dayChanged ? [.selectedDateChanged] : []) + (levelChanged ? [.levelChanged] : [])
        if haptic, InteractionRules.ticks(for: events, enabled: hapticsEnabled()) == 1 { hapticSink() }
        return dayChanged || levelChanged
    }

    func setLevel(_ newLevel: ExploreLevel, haptic: Bool = true) {
        navigate(level: newLevel, haptic: haptic)
    }

    func select(_ day: DayKey, haptic: Bool = true) {
        navigate(to: day, haptic: haptic)
    }

    /// Tapping a date opens it in 일간 (one tick for date + level). Two panes: in the day pane, the
    /// calendar pane keeps its level and scroll (a tick only if the date changed).
    func openDay(_ day: DayKey) {
        navigate(to: day, level: .day)
    }

    /// A date chosen in the day view (week rail, day or week swipe). Two panes: the day pane is
    /// the one in use, and the calendar pane follows.
    @discardableResult
    func selectInDay(_ day: DayKey, listedMonths: [MonthKey], dayHasRecords: Bool = true) -> Bool {
        let changed = navigate(to: day, level: twoPane ? .day : nil)
        if changed { followInCalendar(listedMonths: listedMonths, dayHasRecords: dayHasRecords) }
        return changed
    }

    /// Closing 일간 returns to the view it was opened from, with that view's scroll intact.
    func closeDay() {
        navigate(level: dayReturnLevel == .day ? .month : dayReturnLevel, haptic: false, keepRecordsMonth: true)
    }

    /// The one place a 기록한 날 month is committed (body swipe, rail tap, rail settle).
    /// Selected day stays; at most one tick, none for the same month.
    @discardableResult
    func commitRecordsMonth(_ month: MonthKey, haptic: Bool = true) -> Bool {
        guard month != recordsMonth else { return false }
        recordsMonth = month
        // Two panes: a month the person committed in the calendar pane (swipe, rail) means the
        // calendar pane was used last (paneNavigation.recordedMonthCommit). Silent moves — 오늘,
        // following the day pane, a month that left the list — keep `level`.
        if twoPane, haptic, level != .records { level = .records }
        if haptic, InteractionRules.ticks(for: [.recordedDaysMonthCommit], enabled: hapticsEnabled()) == 1 { hapticSink() }
        return true
    }

    /// 오늘: same view, today selected and scrolled into view even if already selected. No tick.
    func goToday(_ today: DayKey = .today) {
        navigate(to: today, haptic: false)
        focusedMonth = today.monthKey
        if (twoPane ? calendarLevel : level) == .records { commitRecordsMonth(today.monthKey, haptic: false) }
        requestReveal(today)
    }

    func requestReveal(_ day: DayKey, anchorY: CGFloat? = nil) {
        reveal = RevealRequest(day: day, anchorY: anchorY)
    }

    /// Target under (or nearest to) a point in the given level; ties keep the selected day.
    func pinchTarget(at point: CGPoint, in level: ExploreLevel, visibleIn bounds: CGRect? = nil) -> (target: PinchTarget, frame: CGRect)? {
        var frames = pinchFrames[level] ?? [:]
        if let bounds { frames = frames.filter { $0.value.intersects(bounds) } }
        if let hit = frames.first(where: { $0.value.contains(point) }) { return (hit.key, hit.value) }
        func distance(_ rect: CGRect) -> CGFloat {
            let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
            let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
            return dx * dx + dy * dy
        }
        let nearest = frames.min { a, b in
            let da = distance(a.value), db = distance(b.value)
            if da != db { return da < db }
            return a.key == .day(selectedDay)
        }
        return nearest.map { ($0.key, $0.value) }
    }

    func openEditor(for day: DayKey, item: UUID? = nil, keyboard: Bool = true) {
        editorFocusItem = item
        editorStartsWithKeyboard = keyboard
        editorIsStory = false
        editorDay = day
    }

    /// Shows the 8 s 실행 취소 notice (whole-day delete, or the last moment with its story).
    func showUndo(_ undo: PendingUndo) {
        pendingUndo = undo
        let id = undo.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if self?.pendingUndo?.id == id { self?.pendingUndo = nil }
        }
    }

    /// The story's writing screen (UX v0.8 §3) takes the editor's place: same layer, same panes.
    func openStory(for day: DayKey) {
        editorFocusItem = nil
        editorIsStory = true
        editorDay = day
    }
}

/// Registers a view's frame as a pinch anchor while it is on screen.
/// A right click on a date or month (UX v0.4 §6.3), shown as a menu by the pane it came from.
struct ContextMenuRequest: Equatable {
    let target: PinchTarget
    let role: PaneRole
}

/// A secondary (right) click from a mouse or trackpad; touches never trigger it.
struct SecondaryClick: UIGestureRecognizerRepresentable {
    let action: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let recognizer = UITapGestureRecognizer()
        recognizer.buttonMaskRequired = .secondary
        // Pointer only. Without this a finger's touch and hold also counts as a secondary click,
        // so a long press on a 기록한 날 card opened this menu instead of the delete sheet
        // (two steps where Android has one).
        recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended { action() }
    }
}

struct PinchTargetModifier: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.paneRole) private var paneRole
    let target: PinchTarget
    let level: ExploreLevel

    func body(content: Content) -> some View {
        content
            // Pointer (v0.4 §6.3): a highlight under the pointer, and a right-click menu.
            .hoverEffect(.highlight)
            .gesture(SecondaryClick { app.contextMenu = ContextMenuRequest(target: target, role: paneRole) })
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                app.pinchFrames[level, default: [:]][target] = $0
            }
            .onDisappear { app.pinchFrames[level]?[target] = nil }
    }
}

extension View {
    func pinchTarget(_ target: PinchTarget, in level: ExploreLevel) -> some View {
        modifier(PinchTargetModifier(target: target, level: level))
    }
}

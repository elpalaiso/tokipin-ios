import Accessibility
import SwiftUI

/// A real editor and four real archive views operate on a private, memory-only journal.
@MainActor @Observable
final class SampleTour: Identifiable {
    enum Panel { case leaveGuide, invitation }
    /// How the open panel may be closed (v0.5 sheetChrome).
    var panelRules: ScreenChrome.SheetRules { ScreenChrome.sheet(panel == .invitation ? .startOwnRecords : .tourGuideClose) }
    enum Cue: String {
        case daySwipe, dayZoom, recordsSwipe, recordsZoom, monthScroll, monthZoom, yearOpen, pickDay, story

        var title: LocalizedStringKey {
            switch self {
            case .daySwipe: "날짜를 좌우로 쓸어 전날과 다음 날을 둘러보세요."
            case .dayZoom: "두 손가락을 모으면 기록한 날만 보여요."
            case .recordsSwipe: "위의 월 숫자를 누르거나 좌우로 밀어 다른 달을 보세요."
            case .recordsZoom: "두 손가락을 모으면 월간 달력이 보여요."
            case .monthScroll: "위아래로 스크롤해 다른 달을 둘러보세요."
            case .monthZoom: "두 손가락을 모으면 한 해가 보여요."
            case .yearOpen: "월을 누르거나 두 손가락을 벌려 한 달을 펼치세요."
            case .pickDay: "날짜를 눌러 그날의 기록을 열어 보세요."
            case .story: "조각 아래에 그날의 이야기도 쓸 수 있어요."
            }
        }
        static func first(for level: ExploreLevel) -> Self {
            switch level {
            case .day: .daySwipe
            case .records: .recordsSwipe
            case .month: .monthScroll
            case .year: .yearOpen
            }
        }
    }

    let store: RecordStore
    let app = AppModel()
    var guided = true
    var cue = Cue.daySwipe
    var panel: Panel?
    private var savedOnce = false
    var notice: String?

    init(today: DayKey = .today) {
        let pack = SampleGenerator.localized
        store = RecordStore(sample: SampleGenerator.archive(today: today, pack: pack))
        app.today = today
        app.navigate(to: today, level: .day, haptic: false)
        if store.items(on: today).isEmpty {
            let starter = SampleGenerator.items(for: today, pack: pack, starter: true)
            store.updateDraft(Draft(day: today, items: starter, kind: .word, raw: "", changed: false), for: today)
        }
        app.openEditor(for: today, keyboard: false)
    }

    func replay() {
        guided = true
        cue = .first(for: app.level)
    }

    func didSave(_ items: [RecordItem]) {
        let message: String
        if !items.isEmpty && !savedOnce {
            savedOnce = true
            message = String(localized: "첫 기록을 남겼어요.")
        } else {
            message = items.isEmpty ? String(localized: "이날의 기록을 비웠어요.") : String(localized: "기록을 저장했어요.")
        }
        notice = message
        AccessibilityNotification.Announcement(message).post()
        cue = .daySwipe
    }

    func changedLevel(from old: ExploreLevel, to new: ExploreLevel) {
        guard guided, app.editorDay == nil else { return }
        if cue == .story {
            // The guided date tap opens its day on the story cue; leaving 일간 ends the tour like 다음.
            if old == .month && new == .day { return }
            if old == .day && new != .day, TourStory.event(.leaveDay).step == .end { finishGuide(); return }
        }
        cue = old == .year && new == .month ? .pickDay : .first(for: new)
    }

    /// The day 날짜를 눌러 points at and 다음 opens (UX v0.12 `tourPickDayNext`): the month's most
    /// recent day with a story, else its most recent recorded day.
    func pickDay(in month: MonthKey) -> DayKey {
        let days = store.days(in: month).map { (day: $0, story: store.story(on: $0) != nil) }
        return TourStory.pickDayNext(month: month, today: app.today, days: days).open
    }

    func openCalendarDay(_ day: DayKey) {
        let guidedTap = guided && cue == .pickDay && app.level == .month
        app.openDay(day)
        guard guidedTap else { return }
        // UX v0.12 `tourAfterPickDay`: a day without moments has no story row and ends the tour.
        if TourStory.afterPickDay(itemCount: store.items(on: day).count) == .story {
            cue = .story
            AccessibilityNotification.Announcement(String(localized: "조각 아래에 그날의 이야기도 쓸 수 있어요.")).post()
        } else {
            finishGuide()
        }
    }

    /// The last step: '내 기록 시작' (theme dots and 시작).
    private func finishGuide() {
        guided = false
        panel = .invitation
    }

    func changedDay() {
        if guided, app.editorDay == nil, app.level == .day, cue == .daySwipe { cue = .dayZoom }
    }

    func changedRecordsMonth() {
        if guided, app.level == .records, cue == .recordsSwipe { cue = .recordsZoom }
    }

    func scrolledMonth() {
        if guided, app.level == .month, cue == .monthScroll { cue = .monthZoom }
    }

    /// The alternative to each gesture invokes that gesture's semantic navigation action.
    func nextInArchive() {
        guard guided, panel == nil, app.editorDay == nil else { return }
        switch cue {
        case .daySwipe:
            app.select(app.selectedDay.adding(days: -1))
            changedDay()
        case .dayZoom:
            app.setLevel(.records)
        case .recordsSwipe:
            let months = store.recordedMonths.sorted()
            if let index = months.firstIndex(of: app.recordsMonth), months.count > 1 {
                app.commitRecordsMonth(months[index > 0 ? index - 1 : 1])
            }
            changedRecordsMonth()
        case .recordsZoom:
            let day = store.latestDay(in: app.recordsMonth) ?? app.recordsMonth.firstDay
            app.navigate(to: day, level: .month)
            app.requestReveal(day)
        case .monthScroll:
            let first = CalendarRange.firstMonth(today: app.today, earliestRecord: store.earliestDay)
            let target = app.focusedMonth.adding(months: app.focusedMonth <= first ? 1 : -1)
            app.focusedMonth = target
            app.requestReveal(store.latestDay(in: target) ?? target.firstDay)
            scrolledMonth()
        case .monthZoom:
            let day = store.latestDay(in: app.focusedMonth) ?? app.focusedMonth.firstDay
            app.navigate(to: day, level: .year)
            app.requestReveal(day)
        case .yearOpen:
            let month = app.focusedMonth
            let day = month == app.selectedDay.monthKey ? app.selectedDay : store.latestDay(in: month) ?? month.firstDay
            app.navigate(to: day, level: .month)
            app.requestReveal(day)
        case .pickDay:
            openCalendarDay(pickDay(in: app.focusedMonth))
        case .story:
            // 다음 does not open the writing screen; it moves on to the start sheet.
            if TourStory.event(.next).step == .end { finishGuide() }
        }
    }
}

struct SampleTourHost: View {
    @Bindable var tour: SampleTour
    let startJournal: () -> Void
    @State private var confirmed = false
    @State private var windowWidth: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Wider than one column: the last question sits at the bottom within the column's width
    /// (UX v0.4 §3) instead of the centred iPad form sheet.
    private var wide: Bool { windowWidth > ContentColumn.maxWidth }
    private var showsPanel: Bool { wide && tour.panel != nil }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let day = tour.app.editorDay, tour.app.editorIsStory {
                // The story row opens the real writing screen on the sample journal.
                StoryEditorView(day: day).id("story" + day.string)
            } else if let day = tour.app.editorDay {
                EditorView(day: day, focusItem: tour.app.editorFocusItem, startsWithKeyboard: tour.app.editorStartsWithKeyboard,
                           store: tour.store)
                    .id(day)
            } else {
                ExploreView()
            }
        }
        .barPane()
        .accessibilityHidden(tour.panel != nil)
        .environment(tour.store).environment(tour.app).environment(tour)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
        .overlay(alignment: .bottom) {
            // The scrim fades and the panel slides up from the bottom edge, each with its own
            // transition; with Reduce Motion both simply appear.
            ZStack(alignment: .bottom) {
                if showsPanel {
                    Color.black.opacity(0.4).ignoresSafeArea()
                        // v0.5 §4: a scrim tap closes '안내 닫기' but not '내 기록 시작'.
                        .onTapGesture { if tour.panelRules.dismiss.contains(.scrimTap) { tour.panel = nil } }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
                if showsPanel {
                    SampleTourDecision(tour: tour) {
                        tour.panel = nil
                        startJournal()
                    }
                    .padding(.top, 8)
                    .frame(height: typeSize.isAccessibilitySize ? 420 : 240)
                    .frame(maxWidth: ContentColumn.maxWidth)
                    .background(Palette.surfaceCard, in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
                    .transition(.move(edge: .bottom))
                }
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: showsPanel)
        }
        // The panel is not a system sheet: put the tour editor's keyboard away while it is up, as
        // Android does for its sheet, so typing cannot reach the field behind the scrim.
        .onChange(of: showsPanel) { _, shown in
            if shown { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
        }
        .sheet(isPresented: Binding(get: { !wide && tour.panel != nil }, set: { if !$0 { tour.panel = nil } }), onDismiss: {
            if confirmed { confirmed = false; startJournal() }
        }) {
            SampleTourDecision(tour: tour) {
                confirmed = true
                tour.panel = nil
            }
        }
    }
}

private var tourPaper: Color { Palette.accentFill }
private var tourInk: Color { Palette.accentOn }

struct TourRail: View {
    let tour: SampleTour
    let editor: Bool
    let replay: () -> Void
    let next: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Spacer(minLength: 0)
            if tour.panel != nil {
                Color.clear.frame(width: 1, height: 44).accessibilityHidden(true)
            } else if tour.guided {
                Button("다음", action: next)
                    .accessibilityIdentifier("trial.next")
                    .accessibilityHint("안내 동작 실행")
            } else {
                GlassCircleButton(accessibilityLabel: editor ? "입력 안내 다시 보기" : "탐색 안내 다시 보기", action: replay) {
                    Image(systemName: "arrow.counterclockwise").resizable().scaledToFit().padding(2)
                }
                Button("시작") { tour.panel = .invitation }.accessibilityIdentifier("trial.start")
            }
        }
        .buttonStyle(TrialAction()).padding(.horizontal, 14).padding(.vertical, 2)
    }
}

/// 다음 · 시작 · 계속 둘러보기: the shared glass capsule (Figma 07 온보딩).
private struct TrialAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.brandFont(15, .medium).foregroundStyle(Palette.textPrimary)
            .padding(.horizontal, 18).padding(.vertical, 6).frame(minHeight: 44)
            .contentShape(Capsule())
            .glassSurface(in: Capsule())
            .glassPressed(configuration.isPressed)
    }
}

struct TourHint: View {
    let title: LocalizedStringKey
    let editor: Bool
    let dismiss: () -> Void

    var body: some View {
        HStack {
            Text(title).brandFont(13, .medium).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .medium))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(editor ? Text("입력 안내 닫기") : Text("탐색 안내 닫기"))
        }
        .padding(.leading, 12).foregroundStyle(tourInk)
        .background(tourPaper, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
    }
}

private struct SampleTourDecision: View {
    let tour: SampleTour
    let start: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var contentHeight: CGFloat = 0
    private typealias S = ThemeRules.StartSheet

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // No × on either panel (design review 2026-12-03). '내 기록 시작' holds the theme
                // dots and 시작 and cannot be dismissed (UX v0.11, Figma 740:685); '안내 닫기'
                // (Figma 594:16195, titled like Android) offers 계속 둘러보기 / 시작.
                if tour.panel == .invitation {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("이제 나만의 기록을 쌓아가 볼까요?").brandFont(23, .medium, scaling: .full).accessibilityAddTraits(.isHeader)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, S.titleToDots)
                        StartThemeDots()
                            .padding(.bottom, S.dotsToHint)
                        Text("색은 설정에서 언제든 바꿀 수 있어요.").brandFont(13, scaling: .full)
                            .foregroundStyle(Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, S.hintToStart)
                        Button(action: start) { Text("시작").frame(maxWidth: .infinity) }.buttonStyle(TrialAction())
                            .accessibilityIdentifier("trial.confirm")
                    }
                    .padding(.top, 14)
                } else {
                    (tour.app.editorDay != nil ? Text("입력 안내 닫기") : Text("탐색 안내 닫기"))
                        .brandFont(19, .medium, scaling: .full).accessibilityAddTraits(.isHeader)
                        .padding(.top, 14).padding(.bottom, 14)
                    Button { tour.guided = false; tour.panel = nil } label: {
                        Text("계속 둘러보기").frame(maxWidth: .infinity)
                    }.buttonStyle(TrialAction())
                    Button { tour.guided = false; tour.panel = .invitation } label: {
                        Text("시작").frame(maxWidth: .infinity)
                    }.buttonStyle(TrialAction())
                }
            }.padding(.horizontal, 24).padding(.bottom, 20)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(Palette.textPrimary)
        .presentationDetents(detents)
        .accessibilityAddTraits(.isModal)
        .presentationBackgroundInteraction(.disabled)
        // v0.5 §4: '내 기록 시작' has no handle and stays until 시작.
        .presentationDragIndicator(tour.panelRules.handle ? .visible : .hidden)
        .interactiveDismissDisabled(!tour.panelRules.canDismiss)
        .presentationBackground(Palette.surfaceSheet)
    }

    /// '내 기록 시작' fits its content (the dots made it taller); a sheet taller than the screen
    /// scrolls inside with 시작 at the end (UX v0.11 §4).
    private var detents: Set<PresentationDetent> {
        if tour.panel == .invitation { return [.height(max(contentHeight + 8, 240))] }
        return typeSize.isAccessibilitySize ? [.medium, .large] : [.height(240)]
    }
}

/// The four theme dots of the '내 기록 시작' sheet (UX v0.11 §2, Figma 740:685). A dot is its
/// theme's backdrop with its accent in the middle; the theme in use has a ring in the current
/// accent. A tap applies and saves at once, like the settings picker, and the sheet stays.
struct StartThemeDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Haptics.enabledKey) private var hapticsEnabled = true
    private let theme = ThemeState.shared
    private typealias S = ThemeRules.StartSheet

    var body: some View {
        HStack(spacing: S.dotGap) {
            ForEach(ThemeRules.startDots(stored: theme.key.rawValue).dots) { key in dot(key) }
        }
        // The ring draws 5 past its dot, into the margins and gaps around the row (as in Figma).
        .accessibilityElement(children: .contain)
    }

    private func dot(_ key: ThemeKey) -> some View {
        let colors = key.colors
        let ringed = theme.key == key
        return Button { select(key) } label: {
            ZStack {
                Circle().fill(LinearGradient(stops: [
                    .init(color: colors.backgroundTop, location: 0),
                    .init(color: colors.backgroundMiddle, location: 0.45),
                    .init(color: colors.backgroundBottom, location: 1)
                ], startPoint: .topTrailing, endPoint: .bottomLeading))
                Circle().strokeBorder(colors.lineCardBorder, lineWidth: S.dotBorder)
                Circle().fill(colors.accentFill).frame(width: S.accentDot, height: S.accentDot)
            }
            .frame(width: S.dotSize, height: S.dotSize)
            .overlay {
                if ringed {
                    Circle().strokeBorder(Palette.accentFill, lineWidth: S.ringWidth)
                        .frame(width: S.ringSize, height: S.ringSize)
                }
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: key.displayName))
        .accessibilityAddTraits(ringed ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("trial.theme.\(key.rawValue)")
    }

    private func select(_ key: ThemeKey) {
        let result = ThemeRules.startPick(current: theme.key, tapped: key, haptics: hapticsEnabled, reduceMotion: reduceMotion)
        guard let saved = result.saved else { return }
        if result.pick.haptic { Haptics.tick() }
        withAnimation(result.pick.crossfadeMs > 0 ? .easeInOut(duration: Double(result.pick.crossfadeMs) / 1000) : nil) {
            theme.apply(saved)
        }
    }
}

extension View {
    @ViewBuilder
    func trialHighlight(_ active: Bool, radius: CGFloat = 10) -> some View {
        // Keep the control's identity, especially while UIKit is delivering text or composing.
        overlay {
            if active {
                RoundedRectangle(cornerRadius: radius).strokeBorder(tourPaper, lineWidth: 2)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

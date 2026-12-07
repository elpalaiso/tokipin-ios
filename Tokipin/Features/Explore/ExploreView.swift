import SwiftUI

struct PendingUndo: Identifiable {
    let id = UUID()
    let message: String
    let undo: () -> Void
}

private extension View {
    /// A button that exists only for its keyboard shortcut: zero-sized, invisible and out of the
    /// accessibility tree, so it never stands in for the visible control with the same name.
    func shortcutOnly() -> some View {
        accessibilityHidden(true).frame(width: 0, height: 0).opacity(0)
    }
}

/// Which part of the window a screen is drawn in (UX v0.4).
enum PaneRole { case single, calendar, day }

extension EnvironmentValues {
    /// The level the surrounding screen shows: `app.level` in one column, the calendar pane's level
    /// in two panes (where `app.level` is often 일간 while the calendar shows a month). Views decide
    /// whether they are the one on screen with this, not with `app.level`.
    @Entry var shownLevel: ExploreLevel? = nil
    /// True inside a layer that is kept alive but not shown (opacity 0).
    @Entry var layerHidden: Bool = false
    /// False inside a pane: the window draws the backdrop once (v0.4 §2), so a screen covering a
    /// pane hides what it covers instead of painting its own gradient over it.
    @Entry var drawsOwnBackground: Bool = true
    /// Which pane a view is in, so a pinch only cancels the swipes of its own pane.
    @Entry var paneRole: PaneRole = .single
    /// For one column on one side of a fold: how far the window's bottom-trailing corner lies past the column's.
    @Entry var windowCornerShift: CGSize = .zero
}

/// Home: the four explore levels with a shared header, "오늘" and "+".
/// UX v0.4: in two panes it is drawn twice, as the calendar pane (the level it shows, search,
/// views, 오늘) and as the day pane (the selected day, 더보기, pencil or +).
struct ExploreView: View {
    var role: PaneRole = .single
    @Environment(SampleTour.self) private var tour: SampleTour?
    private struct Navigation: Equatable {
        let level: ExploreLevel
        let day: DayKey
        let month: MonthKey
    }
    @Environment(RecordStore.self) private var store
    @Environment(AppModel.self) private var app
    @Environment(\.barTextScaling) private var barScaling
    /// The undo notice lives in AppModel so it outlasts a layout change (the last record deleted in
    /// two panes empties the journal and the window goes back to one column) and shows once.
    private var pendingUndo: PendingUndo? { app.pendingUndo }
    @State private var dayToDelete: DayKey?
    @State private var errorMessage: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Live pinch scale of the current view while two fingers are down.
    @State private var pinchScale: CGFloat = 1
    /// Date or month under the first valid two-finger midpoint; kept for the whole pinch.
    @State private var pinchAnchor: (target: PinchTarget, frame: CGRect)?
    /// Point the zoom grows from, relative to the content area.
    @State private var zoomAnchor: UnitPoint = .center
    /// Per-level scale used for the settle animation after a level change.
    @State private var layerScale: [ExploreLevel: CGFloat] = [:]
    @State private var contentFrame: CGRect = .zero
    @State private var pinchActive = false
    /// Levels built so far besides the one on screen (see `content`).
    @State private var readyLevels: Set<ExploreLevel> = []
    @Environment(\.drawsOwnBackground) private var drawsOwnBackground
    @Environment(\.windowCornerShift) private var windowCornerShift

    /// One column draws its own backdrop, except beside a fold, where the window's shows through
    /// like in the panes.
    private var ownBackdrop: Bool { role == .single && drawsOwnBackground }
    /// The search list covers this screen without a backdrop of its own: hide what it covers.
    private var hiddenUnderSearch: Bool { role != .day && !ownBackdrop && showsSearch }

    /// The level this instance shows.
    private var shown: ExploreLevel {
        switch role {
        case .single: app.level
        case .calendar: app.calendarLevel
        case .day: .day
        }
    }

    /// The search list: over the whole column, or in the calendar pane while searching and while a
    /// result opened from it is highlighted in the day pane.
    private var showsSearch: Bool {
        switch role {
        case .single: app.isSearching
        case .calendar: app.isSearching || app.searchHighlight != nil
        case .day: false
        }
    }

    var body: some View {
        @Bindable var app = app
        ZStack {
            // Two panes, or one column beside a fold: the window draws the backdrop once.
            if ownBackdrop { BrandBackground() }
            VStack(spacing: 0) {
                if let tour {
                    TourRail(tour: tour, editor: false, replay: tour.replay, next: tour.nextInArchive)
                }
                header
                if let tour, tour.guided, !app.isSearching {
                    TourHint(title: tour.cue.title, editor: false) { tour.panel = .leaveGuide }
                        .padding(.bottom, 4)
                }
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                        contentFrame = $0
                        if role == .calendar { app.calendarViewport = $0 }
                    }
            }
            .contentColumn()
            .opacity(hiddenUnderSearch ? 0 : 1)
            .background(
                PinchCatcher(
                    // The day pane takes no pinch (v0.4 §4).
                    isEnabled: role != .day && app.editorDay == nil && !showsSearch && !app.isShowingSettings,
                    onBegin: beginPinch,
                    onChange: { scale in if pinchActive { pinchScale = scale } },
                    onEnd: finishPinch,
                    onWheel: wheelLevel
                )
            )

            if role == .single && store.isEmpty && app.level == .records && !hiddenUnderSearch {
                EmptyHomeRabbit(shift: windowCornerShift)
            }
        }
        .background { keyboardShortcuts }
        .safeAreaInset(edge: .bottom) {
            bottomBar.contentColumn()
                .environment(\.floatsOverContent, true)
                // Under the search list in the calendar pane (no backdrop there), hide it with the rest.
                .opacity(hiddenUnderSearch ? 0 : 1)
                .allowsHitTesting(!hiddenUnderSearch)
        }
        .onChange(of: Navigation(level: app.level, day: app.selectedDay, month: app.recordsMonth)) { old, new in
            guard let tour else { return }
            if old.level != new.level {
                tour.changedLevel(from: old.level, to: new.level)
            } else if old.day != new.day && new.level == .day {
                tour.changedDay()
            } else if old.month != new.month {
                tour.changedRecordsMonth()
            }
        }
        .overlay(alignment: .bottom) {
            if let tour, let notice = tour.notice {
                Text(verbatim: notice).brandFont(14).foregroundStyle(Palette.textPrimary)
                    .padding(10).glassCard(cornerRadius: 14).padding(.bottom, 76)
                    .allowsHitTesting(false)
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(3))
                        if !Task.isCancelled { tour.notice = nil }
                    }
            }
        }
        .overlay {
            if showsSearch {
                VStack(spacing: 0) {
                    if let tour {
                        TourRail(tour: tour, editor: false, replay: { app.isSearching = false; tour.replay() },
                                 next: { app.isSearching = false; tour.nextInArchive() })
                    }
                    SearchView()
                }
                .contentColumn()
                .background { if ownBackdrop { BrandBackground() } else { Color.clear } }.transition(.opacity)
            }
        }
        .sheet(isPresented: role == .day ? .constant(false) : $app.isShowingSettings) {
            // Figma 536:3186: the sheet opens tall enough for all seven rows.
            SettingsView()
                .presentationDetents([.fraction(0.84), .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.surfaceSheet)
                .presentationCornerRadius(28)
        }
        .confirmationDialog(contextTitle, isPresented: Binding(
            get: { app.contextMenu?.role == role }, set: { if !$0 { app.contextMenu = nil } }
        ), titleVisibility: .visible, presenting: app.contextMenu) { request in
            contextActions(request.target)
        }
        .sheet(item: Binding(get: { dayToDelete.map(DayToDelete.init) }, set: { dayToDelete = $0?.day })) { target in
            DeleteDaySheet(day: target.day, count: store.items(on: target.day).count,
                           label: DayStory.deleteDayLabel(story: store.story(on: target.day))) {
                dayToDelete = nil
                deleteDay(target.day)
            } cancel: {
                dayToDelete = nil
            }
        }
        .alert("저장하지 못했어요", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .animation(.easeOut(duration: 0.2), value: pendingUndo?.id)
        .animation(.easeOut(duration: 0.18), value: showsSearch)
    }

    // MARK: Header

    /// Figma 07 · iOS 구현 (536:2715, 540:3915): on the leading side a glass capsule "‹ 2026.11" that
    /// goes up one level and names where it leads (연간 has none); on the trailing side one glass
    /// capsule with 보기 · 검색 · 설정, plus … on a day with records. Two panes show the tools once,
    /// at the window's trailing edge (the day pane); the calendar pane keeps its back capsule.
    private var header: some View {
        // v0.6 §4: the two capsules at their measured widths. When they would come within 8 of
        // each other the tools stand closer (44 → 36 each); the tools capsule moves to a second
        // row, still against the trailing edge, only when that does not fit either.
        HeaderRow(trailingNarrows: true) {
            leadingTitle.headerRow(.leading)
            toolsCapsule.headerRow(.trailing)
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
        .frame(minHeight: 56)
    }

    /// "‹ 2026.11" as a glass capsule when there is a level above, else the plain title (day pane).
    @ViewBuilder
    private var leadingTitle: some View {
        if let parent = parentLevel {
            Button { goBack(to: parent) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 15, weight: .medium))
                    if let title = headerTitle {
                        Text(verbatim: title)
                            .brandFont(17, .medium, relativeTo: .headline, scaling: barScaling)
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(Palette.textPrimary)
                .padding(.leading, 14)
                .padding(.trailing, headerTitle == nil ? 14 : 18)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Capsule())
                .glassSurface(in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityShowsLargeContentViewer {
                Label { Text(verbatim: headerTitle ?? backLabel(parent)) } icon: { Image(systemName: "chevron.left") }
            }
            .accessibilityLabel(Text(backLabel(parent)))
            .accessibilityValue(Text(verbatim: headerSpokenTitle ?? ""))
        } else if let title = headerTitle {
            Text(verbatim: title)
                .brandFont(19, .medium, relativeTo: .title3, scaling: barScaling)
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
                .accessibilityShowsLargeContentViewer()
                .accessibilityLabel(Text(verbatim: headerSpokenTitle ?? title))
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// Tools in one capsule. Two panes: in the day pane only (the window's trailing edge).
    @ViewBuilder
    private var toolsCapsule: some View {
        if role != .calendar {
            GlassToolGroup {
                viewMenu
                if role == .single && app.searchHighlight != nil && app.level == .day {
                    Button { app.isSearching = true } label: { HeaderIcon(systemName: "text.magnifyingglass") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("검색 결과로 돌아가기")
                } else {
                    Button { app.isSearching = true } label: { HeaderIcon(systemName: "magnifyingglass") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("기록 검색")
                }
                if tour == nil {
                    Button { app.isShowingSettings = true } label: { HeaderIcon(systemName: "gearshape") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("설정")
                }
                // The selected day's own menu: deleting the whole day (adding and editing are the
                // bottom + / pencil).
                if dayMenuDay != nil {
                    Menu {
                        Button(role: .destructive) { dayToDelete = dayMenuDay } label: {
                            Label("이날 기록 삭제", systemImage: "trash")
                        }
                    } label: { HeaderIcon(systemName: "ellipsis") }
                    .accessibilityLabel("이날 더보기")
                }
            }
        }
    }

    /// The day … applies to: the selected day when 일간 shows it and it has records.
    private var dayMenuDay: DayKey? {
        let hasRecords = !store.items(on: app.selectedDay).isEmpty
        let tools: [ScreenChrome.Tool] = switch role {
        case .day: Adaptive.dayChrome(selectedDay: app.selectedDay, dayHasRecords: hasRecords).tools
        case .single: ScreenChrome.header(level: shown, selectedDay: app.selectedDay, committedMonth: app.recordsMonth,
                                          visibleMonth: app.focusedMonth, dayHasRecords: hasRecords).tools
        case .calendar: []
        }
        return tools.contains(.more) ? app.selectedDay : nil
    }

    private func backLabel(_ parent: ExploreLevel) -> String {
        switch parent {
        case .year: String(localized: "연간 달력으로")
        case .month: String(localized: "월간 달력으로")
        case .records: String(localized: "기록한 날로")
        case .day: String(localized: "일간으로")
        }
    }

    private var viewMenu: some View {
        Menu {
            Picker("탐색 보기", selection: Binding(get: { menuLevel }, set: {
                app.searchHighlight = nil
                app.setLevel($0)
                app.requestReveal(app.selectedDay)
            })) {
                // Two panes: the menu (in the day pane) switches the calendar pane, so no 일간 (v0.4 §3).
                ForEach(role == .day ? Adaptive.calendarMenu : ExploreLevel.allCases.reversed()) { level in
                    Label(level.title, systemImage: level.systemImage).tag(level)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HeaderIcon(systemName: "square.stack")
        }
        .accessibilityLabel("탐색 보기, \(menuLevel.title)")
    }

    /// The level the view menu changes: the calendar pane's when the menu sits in the day pane.
    private var menuLevel: ExploreLevel { role == .day ? app.calendarLevel : shown }

    private var parentLevel: ExploreLevel? {
        if role == .day { return nil }
        if role == .calendar { return shown == .year ? nil : .year }
        return switch app.level {
        case .day: app.dayReturnLevel
        case .records, .month: .year
        case .year: nil
        }
    }

    /// 일간 "2017.05", 기록한 날 the committed month's year, 월간 the visible month's year,
    /// 연간 none (each year block carries its own).
    private var headerTitle: String? {
        // The shared v0.5 rules (ScreenChrome / Adaptive, run against the spec cases).
        switch role {
        case .day:
            Adaptive.dayChrome(selectedDay: app.selectedDay, dayHasRecords: false).title
        case .calendar:
            Adaptive.calendarChrome(level: app.level, dayReturnLevel: app.dayReturnLevel,
                                    visibleMonth: app.focusedMonth, recordedMonth: app.recordsMonth).backLabel
        case .single:
            ScreenChrome.header(level: shown, selectedDay: app.selectedDay, committedMonth: app.recordsMonth,
                                visibleMonth: app.focusedMonth, dayHasRecords: false).backLabel
        }
    }

    private var headerSpokenTitle: String? {
        switch shown {
        case .day: app.selectedDay.monthKey.spokenLabel
        case .records: MonthKey.spokenYear(app.recordsMonth.year)
        case .month: MonthKey.spokenYear(app.focusedMonth.year)
        case .year: nil
        }
    }

    // MARK: Content

    /// All four views stay alive so each keeps its own scroll position when you come back
    /// (UX v0.1 §2: closing a day returns to the view and place it was opened from).
    private var content: some View {
        ZStack {
            if role != .day {
                if mounts(.year) { layer(.year) { YearView() } }
                if mounts(.month) { layer(.month) { MonthView() } }
                if mounts(.records) {
                    layer(.records) {
                        if store.isEmpty {
                            EmptyHome()
                        } else {
                            RecordsView(onLongPress: { dayToDelete = $0 })
                        }
                    }
                }
            }
            if role != .calendar, mounts(.day) {
                layer(.day) {
                    DayView(onUndo: showUndo, onError: showError)
                        .gesture(SecondaryClick { app.contextMenu = ContextMenuRequest(target: .day(app.selectedDay), role: role) })
                }
            }
        }
        // The first frame draws only the level on screen; the other three (kept ready so a pinch
        // can grow into them) are built right after it instead of holding that frame back.
        .task {
            // One level a frame, so no single frame carries all three.
            for level in ExploreLevel.allCases where !readyLevels.contains(level) {
                try? await Task.sleep(for: .milliseconds(20))
                readyLevels.insert(level)
            }
        }
        // A level left before its turn came stays built, with the place it was scrolled to.
        .onChange(of: shown) { old, _ in readyLevels.insert(old) }
    }

    private func mounts(_ level: ExploreLevel) -> Bool { shown == level || readyLevels.contains(level) }

    private func layer<Content: View>(_ level: ExploreLevel, @ViewBuilder _ content: () -> Content) -> some View {
        let active = shown == level
        let liveScale = active && pinchActive && !reduceMotion ? min(max(pinchScale, 0.5), 2.0) : 1
        return content()
            .environment(\.shownLevel, shown)
            .environment(\.layerHidden, !active)
            .environment(\.paneRole, role)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .scaleEffect(liveScale * (layerScale[level] ?? 1), anchor: zoomAnchor)
            .opacity(active ? 1 : 0)
            .allowsHitTesting(active)
            .accessibilityHidden(!active)
    }

    /// At large text the guide and the week rail leave the day little room, and 오늘 / ✎ would cover
    /// the story the tour's story step points at: they step aside for that step (same as Android).
    private var storyStepClearsBottom: Bool {
        guard let tour, tour.guided, tour.cue == .story, tour.panel == nil else { return false }
        return role != .calendar && shown == .day && dynamicTypeSize >= .xxxLarge  // ≈ Android font scale 1.3 (LargeText.STORY_STEP_CLEAR_SCALE)
    }

    private var bottomBar: some View {
        VStack(spacing: 12) {
            // Two panes: under the day pane only (v0.4 §3).
            if role != .calendar, let pendingUndo {
                UndoToast(message: pendingUndo.message) {
                    pendingUndo.undo()
                    app.pendingUndo = nil
                }
            }
            if !(store.isEmpty && shown == .records) && !storyStepClearsBottom {
                HStack {
                    // Two panes: 오늘 in the calendar pane, pencil or + in the day pane.
                    if role != .day { FloatingCapsuleButton(title: "오늘") { app.goToday() } }
                    Spacer()
                    if role == .calendar {
                        EmptyView()
                    } else if shown == .day && !store.items(on: app.selectedDay).isEmpty {
                        FloatingAddButton(systemImage: "pencil", accessibilityLabel: "이날 기록 편집") {
                            app.openEditor(for: app.selectedDay, keyboard: false)
                        }
                    } else {
                        FloatingAddButton { openAdd() }
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .padding(.bottom, 6)
    }

    // MARK: Pinch (UX v0.1 §2)

    private func beginPinch(at point: CGPoint) {
        // Only pinches that start on the calendar content count (not header or bottom bar).
        guard contentFrame.contains(point) else { pinchActive = false; return }
        pinchActive = true
        // Pagers in the pinching pane settle back (no month/day commit with a pinch, v0.2); a
        // calendar-pane pinch never cancels a swipe in the day pane (v0.4 §4).
        app.isPinching = true
        app.pinchingRole = role
        pinchScale = 1
        pinchAnchor = app.pinchTarget(at: point, in: shown, visibleIn: contentFrame)
        let focus = pinchAnchor.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? point
        zoomAnchor = UnitPoint(
            x: (focus.x - contentFrame.minX) / max(contentFrame.width, 1),
            y: (focus.y - contentFrame.minY) / max(contentFrame.height, 1))
    }

    /// Spread = more detail (연간 → 월간 → 기록한 날 → 일간), pinch = less, one level per gesture.
    /// The anchored date keeps its place on screen in the next view.
    private func finishPinch(_ scale: CGFloat) {
        app.isPinching = false
        app.pinchingRole = nil
        guard pinchActive else { return }
        pinchActive = false
        let from = shown
        let to = InteractionRules.pinchLevel(from: from, scale: scale)
        guard to != from else {
            // Neutral release, cancel or first/last level: back to where it was, no tick.
            withAnimation(.easeOut(duration: InteractionRules.cancelDuration)) { pinchScale = 1 }
            pinchAnchor = nil
            return
        }

        var day = app.selectedDay
        switch pinchAnchor?.target {
        case .day(let anchored):
            day = anchored
        case .month(let month):
            day = month == app.selectedDay.monthKey ? app.selectedDay
                : store.latestDay(in: month) ?? (month == DayKey.today.monthKey ? .today : month.firstDay)
        case nil:
            break
        }
        let anchorY = pinchAnchor.map { ($0.frame.midY - contentFrame.minY) / max(contentFrame.height, 1) }
        pinchAnchor = nil
        app.searchHighlight = nil

        if role == .calendar && to == .day {
            // Spreading 기록한 날 in the calendar pane opens the date in the day pane; the calendar stays.
            withAnimation(.easeOut(duration: InteractionRules.cancelDuration)) { pinchScale = 1 }
            app.navigate(to: day, level: .day)
            return
        }
        if reduceMotion {
            withAnimation(.easeOut(duration: InteractionRules.reduceMotionDuration)) {
                pinchScale = 1
                app.navigate(to: day, level: to)
            }
            app.requestReveal(day, anchorY: anchorY)
            return
        }

        // Grow the old view on through the release scale while the new one settles to 100%
        // from the matching size, both around the anchored date.
        let zoomingIn = to.rawValue > from.rawValue
        layerScale[to] = zoomingIn ? 1 / max(scale, 1) : 1 / min(scale, 1)
        layerScale[from] = scale
        pinchScale = 1
        app.requestReveal(day, anchorY: anchorY)
        withAnimation(.easeOut(duration: InteractionRules.commitDuration)) {
            app.navigate(to: day, level: to)
            layerScale[to] = 1
            layerScale[from] = zoomingIn ? scale * 1.2 : scale * 0.8
        } completion: {
            layerScale[from] = 1
        }
    }

    // MARK: Actions

    /// + opens the day on screen in 일간 (today elsewhere). That day's own draft is resumed;
    /// drafts kept on other days stay where they are.
    /// The header's back: up from the level shown (the calendar pane never "closes" the day pane).
    private func goBack(to parent: ExploreLevel) {
        app.searchHighlight = nil
        if role == .calendar {
            // No tick, like the one column's back (§4).
            app.setLevel(parent, haptic: false)
            app.requestReveal(app.selectedDay)
        } else if app.level == .day {
            app.closeDay()
        } else {
            app.setLevel(parent, haptic: false)
            app.requestReveal(app.selectedDay)
        }
    }

    /// Ctrl + wheel (UX v0.4 §6.3): one level per wheel gesture, from the date under the pointer,
    /// like a pinch that ends past its threshold.
    private func wheelLevel(_ step: Int, at point: CGPoint) {
        guard contentFrame.contains(point), let to = ExploreLevel(rawValue: shown.rawValue + step) else { return }
        var day = app.selectedDay
        switch app.pinchTarget(at: point, in: shown, visibleIn: contentFrame)?.target {
        case .day(let anchored): day = anchored
        case .month(let month):
            day = month == app.selectedDay.monthKey ? app.selectedDay : store.latestDay(in: month) ?? month.firstDay
        case nil: break
        }
        app.searchHighlight = nil
        withAnimation(reduceMotion ? nil : .easeOut(duration: InteractionRules.commitDuration)) {
            app.navigate(to: day, level: role == .calendar && to == .day ? .day : to)
        }
        app.requestReveal(day)
    }

    // MARK: Right-click menu (UX v0.4 §6.3)

    private var contextTitle: String {
        switch app.contextMenu?.target {
        case .day(let day): day.label
        case .month(let month): month.dotted
        case nil: ""
        }
    }

    /// The same actions as tapping, "+"/pencil and the day menu.
    @ViewBuilder
    private func contextActions(_ target: PinchTarget) -> some View {
        switch target {
        case .day(let day):
            let count = store.items(on: day).count
            if role != .day {
                Button(day.label) { app.searchHighlight = nil; app.openDay(day) }
            }
            if count > 0 {
                Button("이날 기록 편집") { app.openEditor(for: day, keyboard: false) }
                Button("이날 기록 \(count)개 삭제", role: .destructive) { dayToDelete = day }
            } else {
                Button("기록 추가") { app.openEditor(for: day) }
            }
        case .month(let month):
            Button(month.dotted) {
                let day = month == app.selectedDay.monthKey ? app.selectedDay : store.latestDay(in: month) ?? month.firstDay
                app.navigate(to: day, level: .month)
                app.requestReveal(day)
            }
        }
        Button("취소", role: .cancel) {}
    }

    // MARK: Keyboard (UX v0.4 §6.3)

    /// Hardware-keyboard shortcuts, as invisible buttons so iPadOS lists them when ⌘ is held.
    /// ⌘ here is Ctrl on Android; the same keys do the same things in both apps. Only the first
    /// screen (one column or the calendar pane) carries them, and not while editing or searching
    /// (the editor and search have their own Esc and ⌘Return).
    @ViewBuilder
    private var keyboardShortcuts: some View {
        if role != .day && app.editorDay == nil && !app.isSearching && !app.isShowingSettings {
            Group {
                Button("새 기록") { openAdd() }.keyboardShortcut("n", modifiers: .command).shortcutOnly()
                Button("검색") { app.isSearching = true }.keyboardShortcut("f", modifiers: .command).shortcutOnly()
                Button("오늘") { app.goToday() }.keyboardShortcut("t", modifiers: .command).shortcutOnly()
                Button("설정") { app.isShowingSettings = true }.keyboardShortcut(",", modifiers: .command).shortcutOnly()
                Button(ExploreLevel.year.title) { switchLevel(.year) }.keyboardShortcut("1", modifiers: .command).shortcutOnly()
                Button(ExploreLevel.month.title) { switchLevel(.month) }.keyboardShortcut("2", modifiers: .command).shortcutOnly()
                Button(ExploreLevel.records.title) { switchLevel(.records) }.keyboardShortcut("3", modifiers: .command).shortcutOnly()
                if role == .single {
                    Button(ExploreLevel.day.title) { switchLevel(.day) }.keyboardShortcut("4", modifiers: .command).shortcutOnly()
                }
                // Esc goes up a level; at the year view there is nothing above and the app stays.
                Button("뒤로") { if let parent = parentLevel { goBack(to: parent) } }.keyboardShortcut(.escape, modifiers: []).shortcutOnly()
                // ← / → a day, with ⇧ a week: the day view (one column) or the day pane.
                if role == .calendar || app.level == .day {
                    Button("이전 날") { stepDay(-1) }.keyboardShortcut(.leftArrow, modifiers: []).shortcutOnly()
                    Button("다음 날") { stepDay(1) }.keyboardShortcut(.rightArrow, modifiers: []).shortcutOnly()
                    Button("이전 주") { stepDay(-7) }.keyboardShortcut(.leftArrow, modifiers: .shift).shortcutOnly()
                    Button("다음 주") { stepDay(7) }.keyboardShortcut(.rightArrow, modifiers: .shift).shortcutOnly()
                }
            }
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    private func switchLevel(_ level: ExploreLevel) {
        app.searchHighlight = nil
        app.setLevel(level)
        app.requestReveal(app.selectedDay)
    }

    private func stepDay(_ days: Int) {
        let day = min(app.selectedDay.adding(days: days), CalendarRange.lastWritableDay(today: app.today))
        app.selectInDay(day, listedMonths: RecordedMonths.visible(recordedMonths: store.recordedMonths, today: app.today),
                        dayHasRecords: !store.items(on: day).isEmpty)
    }

    private func openAdd() {
        // Two panes: "+" (and ⌘N) opens the date the day pane shows.
        app.openEditor(for: shown == .day || app.twoPane ? app.selectedDay : .today)
    }

    private func deleteDay(_ day: DayKey) {
        do {
            let deleted = try store.deleteDay(day)
            let message = deleted.story != nil
                ? String(localized: "이날 기록 \(deleted.items.count)개와 이야기를 삭제했어요.")
                : String(localized: "이날 기록 \(deleted.items.count)개를 삭제했어요.")
            showUndo(PendingUndo(message: message) {
                do { try store.restoreDay(deleted) } catch { showError(error) }
            })
        } catch {
            showError(error)
        }
    }

    private func showUndo(_ undo: PendingUndo) { app.showUndo(undo) }

    private func showError(_ error: Error) {
        errorMessage = String(localized: "저장 공간을 확인한 뒤 다시 시도해 주세요.")
    }
}

/// `accessibilityHidden` on a hidden layer does not reach through a ScrollView: the year, month
/// and 기록한 날 grids stayed in the accessibility tree under the day view, so VoiceOver could land on
/// cells nobody can see. Each layer's scroll content hides itself again from the inside.
private struct LayerAccessibility: ViewModifier {
    @Environment(\.layerHidden) private var hidden
    func body(content: Content) -> some View { content.accessibilityHidden(hidden) }
}

extension View {
    func hiddenWithLayer() -> some View { modifier(LayerAccessibility()) }
}

private struct DayToDelete: Identifiable {
    let day: DayKey
    var id: DayKey { day }
}

/// Whole-day delete confirmation (Figma 570:7494): a bottom sheet naming the date and the number of
/// saved items, 삭제 above 취소. The first focus is 취소 (Figma 04 "삭제 범위").
struct DeleteDaySheet: View {
    let day: DayKey
    /// The count the sheet opened with: it does not fall to 0 while the sheet closes after the delete.
    @State private var count: Int
    /// Fixed when the sheet opens, like the count (UX v0.8 §5).
    @State private var label: DayStory.DeleteLabel
    let delete: () -> Void
    let cancel: () -> Void
    @AccessibilityFocusState private var cancelFocused: Bool
    @State private var height: CGFloat = 220

    init(day: DayKey, count: Int, label: DayStory.DeleteLabel = .day, delete: @escaping () -> Void, cancel: @escaping () -> Void) {
        self.day = day
        _count = State(initialValue: count)
        _label = State(initialValue: label)
        self.delete = delete
        self.cancel = cancel
    }

    private var title: LocalizedStringKey {
        switch label {
        case .day: "이날 기록 \(count)개 삭제"
        case .dayAndStory: "이날 기록 \(count)개와 이야기 삭제"
        case .momentsAndStory: "조각 \(count)개와 이야기 삭제"
        }
    }

    var body: some View {
        // Scrolls when larger text makes it taller than the screen (UX v0.6 stage 2).
        ScrollView {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: DateHeader.editor(day))
                .brandFont(19, .semibold, relativeTo: .title3)
                .foregroundStyle(Palette.textPrimary)
                .accessibilityLabel(Text(verbatim: day.spokenLabel))
                .accessibilityAddTraits(.isHeader)
            // v0.5 §5: 삭제 52 high with the trash and the count, 취소 48 below it.
            GlassCapsuleButton(title: title, systemImage: "trash", tone: .destructive, fullWidth: true,
                               minHeight: ScreenChrome.deleteButtonHeight, action: delete)
            GlassCapsuleButton(title: "취소", fullWidth: true, foreground: Palette.textSecondary,
                               minHeight: ScreenChrome.cancelButtonHeight, action: cancel)
                .accessibilityFocused($cancelFocused)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationBackground(Palette.surfaceCard)
        .presentationCornerRadius(28)
        .onAppear { cancelFocused = true }
    }
}

/// "아직 남긴 기록이 없어요." with a shortcut to the first entry.
struct EmptyHome: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("아직 남긴 기록이 없어요.")
                .brandFont(19, .medium, scaling: .full)
                .foregroundStyle(Palette.textPrimary)
            OutlineCapsuleButton(title: "첫 기록 남기기", systemImage: "plus", tone: .accent) {
                app.openEditor(for: .today)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 28)
    }
}

/// The mascot peeking from the bottom-right corner.
struct EmptyHomeRabbit: View {
    /// The artwork is drawn to peek up from the bottom edge of its square, so it sits flush
    /// with the screen bottom. Size follows the column so every device shows ears, head and eyes.
    /// It runs off the screen's trailing edge. A column on one side of a fold ends at the hinge,
    /// not at the screen: `shift` is how far the screen's bottom-trailing corner lies past the
    /// column's, so the rabbit stays in that corner.
    var shift: CGSize = .zero

    var body: some View {
        GeometryReader { geometry in
            let size = min(max(geometry.size.width * 0.52, 170), 300)
            GlassRabbit()
                .frame(width: size, height: size * GlassRabbit.designSize.height / GlassRabbit.designSize.width)
                .offset(x: size * 0.06 + shift.width, y: shift.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

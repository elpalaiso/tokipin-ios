import SwiftUI

/// 일간: a 7-day rail and the selected day's items in the order they were written.
/// Both page with the finger 1:1 (UX v0.1 §2): the body by one day, the rail by one week.
struct DayView: View {
    @Environment(AppModel.self) private var app
    @Environment(RecordStore.self) private var store
    let onUndo: (PendingUndo) -> Void
    let onError: (Error) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0

    var body: some View {
        let metrics = WeekRailMetrics(typeSize: typeSize, paneWidth: width)
        let step = metrics.layout(selected: app.selectedDay).step
        VStack(spacing: 0) {
            // A page is as many days as the rail shows (UX v0.9 §4): a week, 5 or 3 days.
            SwipePager(region: .weekRail, canMove: { canReach(metrics.layout(selected: app.selectedDay.adding(days: $0 * step)).first) },
                       onCommit: { move($0 / InteractionRules.SwipeRegion.weekRail.step * step) }) { page in
                WeekRail(center: app.selectedDay.adding(days: page * step), metrics: metrics)
            }
            .frame(height: metrics.height)
            Rectangle().fill(Palette.lineDivider).frame(height: 1).padding(.horizontal, 20)
            SwipePager(region: .dayBody, canMove: { canReach(app.selectedDay.adding(days: $0)) }, onCommit: move) { page in
                DayPage(day: app.selectedDay.adding(days: page), onUndo: onUndo, onError: onError)
            }
        }
        .accessibilityAction(named: "다음 날") { if canReach(app.selectedDay.adding(days: 1)) { move(1) } }
        .accessibilityAction(named: "이전 날") { move(-1) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// Days run up to the last day of this month (the newest a record can go).
    private func canReach(_ day: DayKey) -> Bool {
        day <= CalendarRange.lastWritableDay(today: app.today)
    }

    private func move(_ days: Int) {
        let day = min(app.selectedDay.adding(days: days), CalendarRange.lastWritableDay(today: app.today))
        app.selectInDay(day, listedMonths: RecordedMonths.visible(recordedMonths: store.recordedMonths, today: app.today), dayHasRecords: !store.items(on: day).isEmpty)
    }
}

/// Three pages (previous, current, next) that follow a horizontal drag 1:1 and settle
/// or snap back on release. Vertical drags are left to the scroll view inside.
/// A pinch starting mid-drag cancels the move (v0.2: no month/day commit together with a pinch).
struct SwipePager<Page: View>: View {
    let region: InteractionRules.SwipeRegion
    /// Drag progress toward the next page (+1) or previous page (−1); mirrors the body for linked views.
    var onProgress: ((CGFloat) -> Void)? = nil
    /// False for a page outside the range: the drag resists and settles back.
    var canMove: (Int) -> Bool = { _ in true }
    let onCommit: (Int) -> Void
    @ViewBuilder let page: (Int) -> Page

    @Environment(AppModel.self) private var app
    @Environment(\.paneRole) private var paneRole
    /// A pinch in this pager's own pane (the other pane's pinch leaves it alone).
    private var pinchHere: Bool { app.isPinching && (app.pinchingRole ?? paneRole) == paneRole }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var axis: InteractionRules.Axis = .undecided
    @State private var fromEdge = false
    @State private var settling = false
    @State private var cancelled = false
    @GestureState private var touching = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            HStack(spacing: 0) {
                page(-1).frame(width: width).accessibilityHidden(true)
                page(0).frame(width: width)
                page(1).frame(width: width).accessibilityHidden(true)
            }
            .offset(x: -width + offset)
            .contentShape(Rectangle())
            .simultaneousGesture(drag(width: width))
        }
        .clipped()
        .onChange(of: pinchHere) { _, pinching in
            if pinching { cancelDrag() }
        }
        .onChange(of: touching) { _, isTouching in
            // The system took the touch (e.g. pinch or call): settle back without committing.
            if !isTouching && !settling && offset != 0 { cancelDrag() }
        }
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                guard !settling, !cancelled else { return }
                if axis == .undecided {
                    axis = InteractionRules.axis(dx: value.translation.width, dy: value.translation.height)
                    // Screen coordinates: a drag starting at the leading edge belongs to the system.
                    fromEdge = value.startLocation.x < InteractionRules.edgeReserve
                }
                if axis == .horizontal && !fromEdge {
                    let towards = value.translation.width < 0 ? 1 : -1
                    // At the range's end the page only gives a little (rubber band).
                    offset = canMove(towards) ? value.translation.width : value.translation.width * 0.2
                    onProgress?(-offset / max(width, 1))
                }
            }
            .onEnded { value in
                defer { axis = .undecided; cancelled = false }
                guard !settling, !cancelled, axis == .horizontal else { return }
                let delta = InteractionRules.swipeDelta(
                    width: width, dx: value.translation.width, dy: value.translation.height,
                    vx: value.velocity.width, region: region, systemEdgeBack: fromEdge,
                    osCancel: pinchHere)
                settle(delta: delta, width: width)
            }
    }

    private func cancelDrag() {
        guard !settling else { return }
        if touching { cancelled = true }
        axis = .undecided
        withAnimation(.easeOut(duration: InteractionRules.cancelDuration)) {
            offset = 0
            onProgress?(0)
        }
    }

    private func settle(delta: Int, width: CGFloat) {
        guard delta != 0, canMove(delta.signum()) else {
            withAnimation(.easeOut(duration: InteractionRules.cancelDuration)) {
                offset = 0
                onProgress?(0)
            }
            return
        }
        if reduceMotion {
            withAnimation(.easeOut(duration: InteractionRules.reduceMotionDuration)) {
                offset = 0
                onProgress?(0)
                onCommit(delta)
            }
            return
        }
        settling = true
        withAnimation(.easeOut(duration: InteractionRules.commitDuration)) {
            offset = delta > 0 ? -width : width
            onProgress?(delta > 0 ? 1 : -1)
        }
        // A timer rather than the animation's completion: the completion can be dropped when
        // the linked view re-renders mid-animation, which would leave the pager stuck.
        DispatchQueue.main.asyncAfter(deadline: .now() + InteractionRules.commitDuration) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                onCommit(delta)
                offset = 0
                onProgress?(0)
            }
            settling = false
        }
    }
}

/// 일~토 (or the device's week start) for the week containing `center`.
struct WeekRail: View {
    @Environment(AppModel.self) private var app
    @Environment(RecordStore.self) private var store
    let center: DayKey
    let metrics: WeekRailMetrics

    var body: some View {
        let layout = metrics.layout(selected: center)
        let circle = layout.circle
        let symbols = DayKey.weekdaySymbols
        HStack(spacing: 0) {
            ForEach(0..<layout.visible, id: \.self) { offset in
                let day = layout.first.adding(days: offset)
                let selected = day == center
                Button { app.selectInDay(day, listedMonths: RecordedMonths.visible(recordedMonths: store.recordedMonths, today: app.today), dayHasRecords: !store.items(on: day).isEmpty) } label: {
                    VStack(spacing: 8) {
                        Text(symbols[day.weekday])
                            .brandFont(12)
                            .foregroundStyle(Palette.textSecondary)
                        Text("\(day.day)")
                            .brandFont(17, selected ? .semibold : .regular)
                            .foregroundStyle(selected ? Palette.accentOn : Palette.textPrimary)
                            .frame(width: circle, height: circle)
                            .background(selected ? Palette.accentFill : .clear, in: Circle())
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.spokenLabel)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, WeekRailMetrics.sidePadding)
    }
}

/// One page of 일간: the shared empty art on an empty day, else the day's items.
struct DayPage: View {
    @Environment(RecordStore.self) private var store
    @Environment(AppModel.self) private var app
    @State private var position = ScrollPosition(edge: .top)
    /// The offset still to reach after appearing in a new layout; until then nothing is recorded.
    @State private var restoring: CGFloat?
    @State private var appeared = false
    /// Where the scroll view and the story row are, read when the tour's story step begins (not
    /// observed: scrolling must not rebuild the page).
    @State private var reveal = RevealGeometry()
    @State private var revealHeight: CGFloat = 0
    @Environment(SampleTour.self) private var tour: SampleTour?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let day: DayKey
    let onUndo: (PendingUndo) -> Void
    let onError: (Error) -> Void

    /// The tour's story step points at this page's story row.
    private var storyCue: Bool { tour?.guided == true && tour?.cue == .story && tour?.panel == nil && day == app.selectedDay }

    var body: some View {
        ScrollView {
            if store.items(on: day).isEmpty {
                EmptyRecordArt(label: EmptyStateText.day)
                    .containerRelativeFrame([.horizontal, .vertical])
                    .hiddenWithLayer()
            } else {
                DayBody(day: day, onUndo: onUndo, onError: onError, onStoryFrame: { reveal.target = $0 })
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                    .hiddenWithLayer()
            }
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        // The selected day's offset outlives this view: one column ↔ two panes builds a new one.
        .onScrollGeometryChange(for: [CGFloat].self) { g in
            // [offset from the top, the furthest it can go]
            [g.contentOffset.y + g.contentInsets.top,
             max(0, g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom - g.containerSize.height)]
        } action: { _, g in
            // A new view reports its starting offset before it appears: not the person's scroll.
            guard appeared else { return }
            if let target = restoring {
                // The content may be laid out after the first try: keep trying until the offset is
                // reached, or as far as this layout's content goes.
                let reachable = min(target, g[1])
                if abs(g[0] - reachable) < 1 { restoring = nil } else { position.scrollTo(y: reachable); return }
            }
            if day == app.selectedDay { app.dayScroll = (day, max(0, g[0])) }
        }
        .onScrollGeometryChange(for: [CGFloat].self) { [$0.contentOffset.y, $0.containerSize.height, $0.contentInsets.bottom] } action: { _, g in
            reveal.offset = g[0]
            reveal.height = g[1]
            reveal.bottomInset = g[2]
            // The guide above the day arrives a moment later and, at large text, takes much of the
            // screen: reveal again when the visible height changes.
            let visible = (g[1] - g[2]).rounded()
            if visible != revealHeight { revealHeight = visible }
        }
        // UX v0.12 `tourStoryReveal`: entering the story step scrolls once so the highlighted row is in
        // view with a 16 margin, its top never pushed out (no animation with Reduce Motion).
        .task(id: [storyCue ? 1 : 0, revealHeight]) {
            guard storyCue else { return }
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let target = reveal.target else { return }
            let r = TourStory.reveal(targetTop: target.minY, targetBottom: target.maxY, viewTop: 0,
                                     // Ends above the floating bar, not behind it.
                                     viewBottom: reveal.height - reveal.bottomInset, reduceMotion: reduceMotion)
            guard r.scrollBy > 0 else { return }
            let y = reveal.offset + r.scrollBy
            if r.animated {
                withAnimation(.easeOut(duration: 0.3)) { position.scrollTo(y: y) }
            } else {
                position.scrollTo(y: y)
            }
        }
        .onAppear {
            if let saved = app.dayScroll, saved.day == day, saved.y > 0 {
                restoring = saved.y
                position.scrollTo(y: saved.y)
            }
            appeared = true
        }
    }
}

/// One day's items in saved order, all as rows of the same weight (Figma 5-2105: the first
/// item is no longer a large card). Read-only; editing goes through the bottom pencil.
struct DayBody: View {
    @Environment(RecordStore.self) private var store
    @Environment(AppModel.self) private var app
    @Environment(SampleTour.self) private var tour: SampleTour?
    let day: DayKey
    let onUndo: (PendingUndo) -> Void
    let onError: (Error) -> Void
    /// The story row's highlight box in the scroll view's visible coordinates.
    var onStoryFrame: ((CGRect) -> Void)? = nil

    var body: some View {
        let items = store.items(on: day)
        VStack(spacing: 0) {
            ForEach(items) { item in
                row(item)
            }
            storyRow(itemCount: items.count)
        }
    }

    /// 이야기 below the last moment (UX v0.8 §2): the dim "이날의 이야기 쓰기" or the whole story,
    /// smaller than the moments, line breaks kept, never cut. Either opens the writing screen.
    @ViewBuilder
    private func storyRow(itemCount: Int) -> some View {
        let story = store.story(on: day)
        let entry = DayStory.entry(itemCount: itemCount, story: story, draft: store.storyDraft(for: day))
        if entry.row != .none {
            let highlighted = app.searchHighlight == DayStory.searchHighlightID
            // A tap, not a Button: the row is as wide as the page, so a Button would still be under
            // the finger at the end of a sideways swipe and open the story of the day being left.
            // A tap fails once the finger moves.
            Group {
                Group {
                    if let story {
                        StoryText(text: story, opacity: DayStory.storyOpacity)
                    } else {
                        StoryText(text: String(localized: "이날의 이야기 쓰기"), opacity: DayStory.promptOpacity)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: story == nil ? .leading : .topLeading)
                .padding(.leading, 6)
                .padding(.vertical, highlighted ? 6 : 0)
                .background(highlighted ? Palette.textPrimary.opacity(0.08) : .clear)
                .overlay(alignment: .leading) {
                    if highlighted { Rectangle().fill(Palette.textSecondary).frame(width: 2) }
                }
                .contentShape(Rectangle())
            }
            .onTapGesture { app.openStory(for: day) }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { app.openStory(for: day) }
            // UX v0.12 `tourStoryTarget`: the tour ring 8 outside the story, or on the faint row's tap
            // area (up to 338 wide).
            .overlay(alignment: .leading) {
                if tour?.guided == true && tour?.cue == .story && day == app.selectedDay {
                    RoundedRectangle(cornerRadius: TourStory.highlightRadius)
                        .strokeBorder(Palette.accentFill, lineWidth: TourStory.highlightWidth)
                        .padding(story == nil ? 0 : -TourStory.storyInset)
                        .frame(maxWidth: story == nil ? TourStory.promptWidth : .infinity)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .scrollView).insetBy(dx: 0, dy: story == nil ? 0 : -TourStory.storyInset)
            } action: { onStoryFrame?($0) }
            .padding(.top, DayStory.gapAfterLastMoment - (story == nil ? 10 : 0))
            .accessibilityLabel(story.map { Text("이야기, \($0)") } ?? Text("이날의 이야기 쓰기"))
            .accessibilityHint(story == nil ? Text("") : Text("편집하려면 두 번 탭"))
            .accessibilityIdentifier("day.story")
        }
    }

    private func row(_ item: RecordItem) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if item.kind == .place || item.kind == .time { KindIcon(kind: item.kind, size: 17) }
                Text(item.displayValue)
                    .brandFont(item.kind == .emoji ? 26 : 21, scaling: .full)
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
            }
            .padding(.leading, 6)
            // A value that wraps keeps clear of the lines above and below; one line is still 66.
            .padding(.vertical, 10)
            .frame(minHeight: 66)
            .background(app.searchHighlight == item.id ? Palette.textPrimary.opacity(0.08) : .clear)
            .overlay(alignment: .leading) {
                if app.searchHighlight == item.id {
                    Rectangle().fill(Palette.textSecondary).frame(width: 2)
                }
            }
            Rectangle().fill(Palette.lineDivider).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Story text at 16 with the design's 27 line height (scaled with the text size).
private struct StoryText: View {
    let text: String
    let opacity: Double
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let font = BrandFont.uiFont(DayStory.textSize, scaling: .full,
                                    compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize)))
        Text(verbatim: text)
            .brandFont(DayStory.textSize, scaling: .full)
            .lineSpacing(max(0, DayStory.lineHeight * font.pointSize / DayStory.textSize - font.lineHeight))
            .foregroundStyle(Palette.textPrimary.opacity(opacity))
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
    }
}

/// Sizes of the week rail measured from its text (UX v0.6 stage 2, v0.9 §4): the day circle
/// holds its number and the rail holds the weekday line, 8, the circle and 5 above and below.
/// The rail shows 7, 5 or 3 days, as many as fit the pane (`CalendarText.weekRail`).
struct WeekRailMetrics {
    static let sidePadding: CGFloat = 12
    let circle: CGFloat
    let height: CGFloat
    private let railWidth: CGFloat
    private let numberHeight: CGFloat
    private let weekdayWidth: CGFloat

    init(typeSize: DynamicTypeSize, paneWidth: CGFloat = 0) {
        let weekday = CalendarText.font(12, .regular, typeSize)
        let number = CalendarText.font(17, .semibold, typeSize)
        numberHeight = number.lineHeight
        weekdayWidth = CalendarText.widest(DayKey.weekdaySymbols, weekday)
        railWidth = paneWidth > 0 ? paneWidth - 2 * Self.sidePadding : .infinity
        circle = max(CalendarText.weekRailCircleMin, ceil(numberHeight) + CalendarText.weekRailCirclePadding)
        height = max(74, ceil(weekday.lineHeight) + 8 + circle + 10)
    }

    func layout(selected: DayKey) -> CalendarText.WeekRail {
        CalendarText.weekRail(railWidth: railWidth, numberHeight: numberHeight, weekdayWidth: weekdayWidth,
                              selected: selected, weekStart: selected.weekStart())
    }
}

/// Plain storage for the tour's story reveal: written on every scroll, read once.
final class RevealGeometry {
    var offset: CGFloat = 0
    var height: CGFloat = 0
    /// What the floating 오늘 / ✎ bar covers at the bottom of the scroll view.
    var bottomInset: CGFloat = 0
    var target: CGRect?
}

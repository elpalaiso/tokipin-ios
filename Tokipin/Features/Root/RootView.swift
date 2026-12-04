import SwiftUI

/// Launch → (skeleton if slow) → first-run editor, explore, or the read-failure screen.
struct RootView: View {
    @Environment(RecordStore.self) private var store
    @Environment(AppModel.self) private var app
    @Environment(UsageAnalytics.self) private var usage
    @State private var inviteFromEditor = false
    @State private var inviteFromExplore = false
    @State private var delayEditorKeyboard = false
    @State private var showSkeleton = false
    @State private var sampleTour: SampleTour?
    @State private var didRoute = false
    /// Continues the system launch screen (same colour and icon) until the first read is done,
    /// as Android keeps its splash; a slow read hands over to the skeleton instead.
    @State private var showSplash = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var app = app
        ZStack {
            BrandBackground()
            switch store.state {
            case .idle, .loading:
                if showSkeleton { LoadingSkeleton().contentColumn() }
            case .failed:
                RecoveryView { Task { await load() } }.contentColumn()
            case .loaded:
                if let sampleTour {
                    SampleTourHost(tour: sampleTour, startJournal: startJournal)
                } else if didRoute {
                    PaneContainer(editorAllowsKeyboard: !delayEditorKeyboard)
                        .usageSharingInvitation(isPresented: $inviteFromEditor, onJoin: { usage.setEnabled(true) }) { delayEditorKeyboard = false }
                }
            }
        }
        .overlay {
            if showSplash { LaunchSplash().transition(.opacity) }
        }
        .usageSharingInvitation(isPresented: $inviteFromExplore, onJoin: { usage.setEnabled(true) })
        .task { await load() }
        // The month may roll over while the app is in the background or the time zone changes.
        .onChange(of: scenePhase) { _, phase in if phase == .active { refreshToday() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in refreshToday() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshToday() }
    }

    private func hideSplash() {
        guard showSplash else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { showSplash = false }
    }

    private func refreshToday() {
        let now = DayKey.today
        if app.today != now { app.today = now }
    }

    private func load() async {
        showSkeleton = false
        let started = Date()
        let slow = Task {
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled {
                showSkeleton = true
                hideSplash()
            }
        }
        await store.load()
        slow.cancel()
        // Long enough to be seen as a splash, never longer than the read itself needs.
        let remaining = 0.6 - Date().timeIntervalSince(started)
        if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
        defer { hideSplash() }
        guard store.state == .loaded, !didRoute else { return }
        didRoute = true
        #if DEBUG
        // UI tests (TokipinUITests): start from the shared calendar-range fixture, past the first
        // run and the usage invitation, so screens can be driven without setup taps.
        if ProcessInfo.processInfo.arguments.contains("-uiTestOneRecordToday") {
            // A journal with a single record, today: deleting it empties the journal.
            try? store.replaceAll(with: RecordArchive(days: []))
            try? store.save(day: .today, items: [RecordItem(kind: .word, value: "하나")])
            store.markEditorOpened()
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-uiTestDayFixture") {
            // Record CRUD tests (RecordCRUDUITests): today with three items, yesterday with one.
            try? store.replaceAll(with: RecordArchive(days: []))
            try? store.save(day: .today, items: [RecordItem(kind: .word, value: "사과"),
                                                 RecordItem(kind: .place, value: "연남동"),
                                                 RecordItem(kind: .word, value: "바나나")])
            try? store.save(day: DayKey.today.adding(days: -1), items: [RecordItem(kind: .word, value: "어제")])
            store.markEditorOpened()
            app.openDay(.today)
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-uiTestOpenRecords") {
            // Relaunch in RecordCRUDUITests: whatever is saved, shown on 기록한 날.
            store.markEditorOpened()
            app.navigate(level: .records, haptic: false)
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-uiTestOpenToday") {
            // Relaunch in RecordCRUDUITests: whatever is saved, shown on today's 일간.
            store.markEditorOpened()
            app.openDay(.today)
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-uiTestRangeFixture"),
           let url = Bundle.main.url(forResource: "calendar-range-records", withExtension: "json"),
           let archive = try? JSONDecoder.tokipin.decode(RecordArchive.self, from: Data(contentsOf: url)) {
            try? store.replaceAll(with: archive)
            store.markEditorOpened()
            return
        }
        #endif
        if store.needsSampleCalendar(hasUsageChoice: usage.hasChoice) {
            sampleTour = SampleTour()
            return
        }
        routeToJournal()
    }

    private func startJournal() {
        guard sampleTour != nil else { return }
        store.completeSampleCalendar()
        sampleTour = nil
        routeToJournal()
    }

    /// The journal opens on 월간 달력 with today selected (UX v0.7 §1, `JournalStart.launch`). An
    /// interrupted entry comes back in the editor on top; the very first launch opens today's editor.
    private func routeToJournal() {
        let offer = usage.claimInvitation()
        let today = DayKey.today
        app.today = today
        let start = JournalStart.launch(today: today, draftDay: store.latestDraft?.day,
                                        firstLaunchEmpty: store.isFirstLaunch && store.isEmpty)
        app.navigate(to: start.selectedDay, level: start.level, haptic: false)
        app.focusedMonth = start.focusedMonth
        app.requestReveal(start.revealDay)
        if let editorDay = start.editorDay {
            inviteFromEditor = offer
            delayEditorKeyboard = offer
            app.openEditor(for: editorDay)
        } else {
            inviteFromExplore = offer
        }
    }
}

/// Shown only when reading takes long. Hidden from VoiceOver except one announcement.
struct LoadingSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Capsule().frame(width: 76, height: 34)
                Spacer()
                Circle().frame(width: 34, height: 34)
                Circle().frame(width: 34, height: 34)
            }
            Capsule().frame(width: 74, height: 12)
            RoundedRectangle(cornerRadius: 18).frame(height: 148)
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 18).frame(height: 130)
                RoundedRectangle(cornerRadius: 18).frame(height: 130)
            }
            Spacer()
        }
        .foregroundStyle(Palette.surfaceEmpty)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .accessibilityElement()
        .accessibilityLabel("기록을 불러오는 중이에요.")
    }
}

struct RecoveryView: View {
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("기록을 불러오지 못했어요")
                .brandFont(22, .semibold, scaling: .full)
            Text("기기에 저장된 기록을 읽을 수 없어요.\n잠시 후 다시 시도해 주세요.")
                .brandFont(15, scaling: .full)
                .foregroundStyle(Palette.textSecondary)
            OutlineCapsuleButton(title: "다시 시도", action: retry)
                .padding(.top, 8)
            Spacer()
        }
        .foregroundStyle(Palette.textPrimary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.top, 60)
    }
}

/// Same picture as the UILaunchScreen in Info.plist (LaunchBackground + LaunchIcon centred in
/// the safe area), so the hand-off from the system launch screen is invisible.
struct LaunchSplash: View {
    var body: some View {
        ZStack {
            Color("LaunchBackground").ignoresSafeArea()
            Image("LaunchIcon")
        }
        .accessibilityHidden(true)
    }
}

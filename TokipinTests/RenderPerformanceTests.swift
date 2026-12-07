import XCTest
import SwiftUI
import UIKit
@testable import Tokipin

/// Main-thread time the calendars take to draw and to scroll, with the shared 10-year seed. Each
/// screen is put in the test host's window and its scroll view is moved in steps, as a finger
/// would; the time is the main thread's CPU time, so waiting for the run loop does not count.
/// Prints numbers for before/after comparison (`PerformanceTests.report`); assertions only guard
/// that a screen was found to scroll.
@MainActor
final class RenderPerformanceTests: XCTestCase {
    private var window: UIWindow!
    private var previousRoot: UIViewController?

    override func setUp() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = try XCTUnwrap(scene.windows.first { $0.isKeyWindow } ?? scene.windows.first)
        previousRoot = window.rootViewController
    }

    override func tearDown() async throws {
        window?.rootViewController = previousRoot
    }

    private func mainThreadMilliseconds() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Double(time.tv_sec) * 1000 + Double(time.tv_nsec) / 1_000_000
    }

    private func settle(_ seconds: TimeInterval = 0.02) {
        window.layoutIfNeeded()
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func scrollViews(in view: UIView) -> [UIScrollView] {
        var found: [UIScrollView] = []
        if let scroll = view as? UIScrollView { found.append(scroll) }
        for child in view.subviews { found += scrollViews(in: child) }
        return found
    }

    /// False under a layer that is faded out (the levels that are not on screen).
    private func isShown(_ view: UIView) -> Bool {
        var current: UIView? = view
        while let node = current {
            if node.isHidden || node.alpha == 0 || node.layer.opacity == 0 { return false }
            current = node.superview
        }
        return true
    }

    private func store() async throws -> RecordStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = RecordStore(directory: directory, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.load()
        try store.replaceAll(with: SampleGenerator.archive(today: PerformanceTests.today, years: 10))
        return store
    }

    /// Draws `level`, then scrolls the tallest scroll view on screen `steps` times by `step` points.
    private func measure(_ name: String, level: ExploreLevel, steps: Int, step: CGFloat) async throws {
        let store = try await store()
        let app = AppModel()
        app.today = PerformanceTests.today
        app.navigate(to: PerformanceTests.today, level: level, haptic: false)
        app.focusedMonth = PerformanceTests.today.monthKey
        let usage = UsageAnalytics(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                                   client: UsageAnalyticsClient(available: false, setEnabled: { _ in }, recordSave: {}))
        let root = ExploreView().environment(store).environment(app).environment(usage)
            .environment(\.dynamicTypeSize, .large)

        var start = mainThreadMilliseconds()
        window.rootViewController = UIHostingController(rootView: root)
        window.layoutIfNeeded()
        CATransaction.flush()
        let firstFrame = mainThreadMilliseconds() - start
        // The other levels are built in turns after the first frame: let those turns run.
        for _ in 0..<8 { settle(0.03); try await Task.sleep(for: .milliseconds(10)) }
        settle(0.1)
        PerformanceTests.report(String(format: "PERF render %@ first frame: %.1f ms, settled: %.1f ms", name, firstFrame,
                                       mainThreadMilliseconds() - start))

        let candidates = scrollViews(in: window).filter { $0.window != nil && !$0.isHidden && $0.alpha > 0 }
        let scroll = try XCTUnwrap(candidates.filter { $0.accessibilityElementsHidden == false && isShown($0) }.max { $0.contentSize.height < $1.contentSize.height })
        let origin = scroll.contentOffset
        start = mainThreadMilliseconds()
        var worst = 0.0
        for index in 1...steps {
            let before = mainThreadMilliseconds()
            // Towards older months where the calendar opened at its newest end, else downwards.
            let moved = CGFloat(index) * step
            let limit = max(scroll.contentSize.height - scroll.bounds.height, 0)
            let y = origin.y >= moved ? origin.y - moved : min(origin.y + moved, limit)
            scroll.contentOffset = CGPoint(x: origin.x, y: y)
            settle(0.005)
            worst = max(worst, mainThreadMilliseconds() - before)
        }
        let total = mainThreadMilliseconds() - start
        PerformanceTests.report(String(format: "PERF render %@ scroll %d x %.0fpt: %.1f ms (%.2f per step, worst %.1f)",
                                       name, steps, step, total, total / Double(steps), worst))
        XCTAssertGreaterThan(scroll.contentSize.height, 0, name)
    }

    func testMonthViewScroll() async throws {
        try await measure("month", level: .month, steps: 120, step: 120)
    }

    func testYearViewScroll() async throws {
        try await measure("year", level: .year, steps: 60, step: 120)
    }

    func testRecordsViewScroll() async throws {
        try await measure("records", level: .records, steps: 40, step: 60)
    }

    func testDayViewDraw() async throws {
        try await measure("day", level: .day, steps: 10, step: 30)
    }

    /// Typing a query that matches most records ("20" on the way to "2026"): the list is made again
    /// for every character.
    func testSearchTyping() async throws {
        let store = try await store()
        _ = store.search("산책")
        let app = AppModel()
        app.today = PerformanceTests.today
        app.isSearching = true
        let usage = UsageAnalytics(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                                   client: UsageAnalyticsClient(available: false, setEnabled: { _ in }, recordSave: {}))
        window.rootViewController = UIHostingController(rootView: ExploreView().environment(store).environment(app).environment(usage))
        settle(0.3)
        for query in ["2", "20", "202", "2026", "2026.", "2026.1", "산", "산책", "단어", "이야기"] {
            let start = mainThreadMilliseconds()
            app.searchQuery = query
            settle(0.05)
            PerformanceTests.report(String(format: "PERF render search \"%@\": %.1f ms", query, mainThreadMilliseconds() - start))
        }
    }
}

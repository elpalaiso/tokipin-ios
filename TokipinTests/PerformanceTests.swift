import XCTest
@testable import Tokipin

/// Timings with the shared large seed: the web trial generator over the 10 years ending
/// 2026-11-26 (SampleGenerator.archive(today:years: 10)). Prints milliseconds per operation;
/// assertions only guard behaviour, the numbers are for before/after comparison.
@MainActor
final class PerformanceTests: XCTestCase {
    static let today = DayKey(year: 2026, month: 11, day: 26)

    /// Simulator tests run on the Mac, so results go to a host file next to the build products.
    static func report(_ line: String) {
        print(line)
        let url = URL(fileURLWithPath: "/tmp/tokipin-perf.txt")
        let data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(data); try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    private func time(_ label: String, repeat count: Int = 1, _ body: () throws -> Void) rethrows {
        let start = CFAbsoluteTimeGetCurrent()
        for _ in 0..<count { try body() }
        let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000 / Double(count)
        Self.report(String(format: "PERF %@: %.2f ms", label, ms))
    }

    private func loadedStore() async throws -> (RecordStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = RecordStore(directory: dir, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.load()
        try store.replaceAll(with: SampleGenerator.archive(today: Self.today, years: 10))
        return (store, dir)
    }

    func testLargeSeedShape() {
        let archive = SampleGenerator.archive(today: Self.today, years: 10)
        let items = archive.days.reduce(0) { $0 + $1.items.count }
        Self.report("PERF seed: \(archive.days.count) days, \(items) items, first \(archive.days.first!.date.string)")
        XCTAssertEqual(archive.days.first?.date.string, "2016-11-27")
        XCTAssertGreaterThan(archive.days.count, 3000)
        // Same counts as the Android port of the scene sets (tokipin-android PR 25).
        let korean = SampleGenerator.archive(today: Self.today, years: 10, pack: SampleGenerator.pack(for: "ko"))
        XCTAssertEqual(korean.days.reduce(0) { $0 + $1.items.count }, 9989)
        XCTAssertEqual(korean.days.filter { $0.story != nil }.count, 612)
    }

    func testTimings() async throws {
        let (store, dir) = try await loadedStore()

        // Launch: reading the file.
        let reread = RecordStore(directory: dir, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let start = CFAbsoluteTimeGetCurrent()
        await reread.load()
        Self.report(String(format: "PERF load: %.2f ms", (CFAbsoluteTimeGetCurrent() - start) * 1000))
        XCTAssertEqual(reread.records.count, store.records.count)
        // The index is made in the background after loading; the first search finds it ready.
        try await Task.sleep(for: .seconds(1))
        time("search 산책 (first after launch)") { XCTAssertFalse(reread.search("산책").isEmpty) }
        XCTAssertEqual(reread.search("산책").map(\.id), store.search("산책").map(\.id))

        let months = CalendarRange.months(from: MonthKey(year: 2016, month: 11), through: Self.today.monthKey)
        // 월간: one MonthGrid per month asks for its days.
        time("days(in:) x all months", repeat: 5) { for m in months { _ = store.days(in: m) } }
        // 연간: one MiniMonth per month, each also checks the range.
        time("year view month summaries", repeat: 5) {
            for m in months {
                _ = Set(store.days(in: m).map(\.day))
                _ = CalendarRange.contains(m, today: Self.today, earliestRecord: store.earliestDay)
                _ = m.weeks()
            }
        }
        time("month sections", repeat: 20) {
            _ = CalendarRange.monthSections(today: Self.today, recordedMonths: store.recordedMonths, expanded: [])
        }
        time("visible months (기록한 날)", repeat: 20) {
            _ = RecordedMonths.visible(recordedMonths: store.recordedMonths, today: Self.today)
        }
        time("search 산책 (first, builds index)") { _ = store.search("산책") }
        time("search 산책", repeat: 5) { _ = store.search("산책") }
        time("search 2025.03", repeat: 5) { _ = store.search("2025.03") }
        // A day saved through the cache reads back identically.
        try store.save(day: Self.today.adding(days: -400), items: [RecordItem(kind: .place, value: "확인")])
        let check = RecordStore(directory: dir, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await check.load()
        XCTAssertEqual(check.records, store.records)
        try time("export", repeat: 3) { _ = try store.exportData() }
        try time("save one day", repeat: 5) {
            try store.save(day: Self.today, items: [RecordItem(kind: .word, value: "측정")])
        }
    }

    func testIndexFollowsWrites() async throws {
        let (store, _) = try await loadedStore()
        let first = try XCTUnwrap(store.earliestDay)
        let removed = try store.deleteDay(first)
        XCTAssertEqual(store.earliestDay, store.records.keys.min())
        XCTAssertFalse(store.days(in: first.monthKey).contains(first))
        try store.restoreDay(removed)
        XCTAssertEqual(store.earliestDay, first)
        let old = DayKey(year: 2001, month: 2, day: 3)
        try store.save(day: old, items: [RecordItem(kind: .word, value: "옛날")])
        XCTAssertEqual(store.earliestDay, old)
        XCTAssertTrue(store.recordedYears.contains(2001))
        XCTAssertEqual(store.search("옛날").map(\.day), [old])
        try store.deleteDay(old)
        XCTAssertFalse(store.recordedYears.contains(2001))
        XCTAssertEqual(store.earliestDay, first)
        XCTAssertTrue(store.search("옛날").isEmpty)
    }
    /// Per-render costs that every calendar cell and text pays: the brand font for a text size,
    /// the widest day number a month grid measures, and one editor/story keystroke's draft write.
    func testRenderAndTypingCosts() async throws {
        let sizes: [CGFloat] = [7, 9.5, 11, 12, 13, 14, 15, 16, 17, 18, 20, 30]
        let traits = UITraitCollection(preferredContentSizeCategory: .large)
        time("brand font x1000", repeat: 3) {
            for i in 0..<1000 { _ = BrandFont.uiFont(sizes[i % sizes.count], i % 2 == 0 ? .regular : .semibold, compatibleWith: traits) }
        }
        time("month grid measure x100", repeat: 3) {
            for _ in 0..<100 {
                let font = CalendarText.font(14, .semibold, .large)
                _ = CalendarText.widestDayNumber(font)
            }
        }
        let (store, _) = try await loadedStore()
        let day = Self.today
        var draft = Draft(day: day, items: store.items(on: day), kind: .word, raw: "", editingID: nil, changed: true)
        time("editor keystroke draft x50") {
            for i in 0..<50 {
                draft.raw = String(repeating: "가", count: i % 20 + 1)
                store.updateDraft(draft, for: day)
            }
        }
        time("story keystroke draft x50") {
            for i in 0..<50 { store.updateStoryDraft(String(repeating: "나", count: i + 1), for: day) }
        }
    }

    /// What the calendars pay per cell and per row on every render: date labels for VoiceOver,
    /// times, weekday names, and what the search list pays for a query that matches most records.
    func testLabelAndSearchCosts() async throws {
        let days = (0..<1000).map { Self.today.adding(days: -$0) }
        let months = CalendarRange.months(from: MonthKey(year: 2016, month: 11), through: Self.today.monthKey)
        time("displayLocale x1000") { for _ in 0..<1000 { _ = TimeRules.displayLocale } }
        time("day.spokenLabel x1000") { for day in days { _ = day.spokenLabel } }
        time("day.label x1000") { for day in days { _ = day.label } }
        time("day.weekdaySymbol x1000") { for day in days { _ = day.weekdaySymbol } }
        time("day.string x1000") { for day in days { _ = day.string } }
        time("month.spokenLabel x\(months.count)") { for month in months { _ = month.spokenLabel } }
        time("month.monthName x\(months.count)") { for month in months { _ = month.monthName } }
        time("spokenYear x100") { for year in 1926..<2026 { _ = MonthKey.spokenYear(year) } }
        time("empty month text x100") { for month in months.prefix(100) { _ = EmptyStateText.month(month) } }
        time("time display x1000") { for i in 0..<1000 { _ = TimeRules.display(TimeRules.canonical(hour: i % 24, minute: i % 60)) } }
        time("ordered weekday symbols x1000") { for _ in 0..<1000 { _ = DayKey.orderedWeekdaySymbols() } }
        time("very short weekday symbols x1000") { for _ in 0..<1000 { _ = DayKey.orderedVeryShortWeekdaySymbols() } }
        time("month.weeks + first column x1000") { for i in 0..<1000 { let m = months[i % months.count]; _ = m.weeks(); _ = m.firstDay.column() } }

        let (store, _) = try await loadedStore()
        _ = store.search("산책")
        for query in ["20", "2", "단어", "이야기", "이", "산책", "2025.03"] {
            var count = 0
            time("search \(query)", repeat: 1) { count = store.search(query).count }
            Self.report("PERF   results \(count)")
        }
        let all = store.search("20")
        time("result ids x\(all.count)") { for result in all { _ = result.id } }
    }
}

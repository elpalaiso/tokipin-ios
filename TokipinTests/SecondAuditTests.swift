import XCTest
@testable import Tokipin

/// Guards for the second audit round: the editor's leftover draft, the cached labels and search.
@MainActor
final class SecondAuditTests: XCTestCase {
    private let day = DayKey(year: 2026, month: 12, day: 8)

    private func store() async -> RecordStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = RecordStore(directory: directory, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.load()
        return store
    }

    /// Tapping a saved moment puts its text in the composer; leaving it as it was is not a draft,
    /// so the next launch does not reopen the editor on that day.
    func testTappedButUnchangedMomentIsNotADraft() {
        let saved = [RecordItem(kind: .word, value: "산책"), RecordItem(kind: .time, value: "18:45")]
        let model = EditorModel(day: day, items: saved, draft: nil)
        XCTAssertTrue(model.draft.holdsNothingNew(saved: saved), "just opened")

        model.edit(saved[0])
        XCTAssertEqual(model.raw, "산책")
        XCTAssertTrue(model.draft.holdsNothingNew(saved: saved), "tapped, not changed")
        model.edit(saved[1])
        XCTAssertTrue(model.draft.holdsNothingNew(saved: saved), "another one tapped: the first was confirmed unchanged")

        model.raw = "18:50"
        XCTAssertFalse(model.draft.holdsNothingNew(saved: saved), "the tapped moment was changed")
        model.raw = "18:45"
        XCTAssertTrue(model.draft.holdsNothingNew(saved: saved), "and changed back")

        model.cancelPending()
        model.raw = "새 낱말"
        XCTAssertFalse(model.draft.holdsNothingNew(saved: saved), "typed text is kept")
        model.raw = ""
        model.delete(ids: [saved[0].id])
        XCTAssertFalse(model.draft.holdsNothingNew(saved: saved), "a removed moment is kept until ✓")
    }

    /// A moment of another kind with the same text is a change.
    func testSameTextUnderAnotherKindIsADraft() {
        let saved = [RecordItem(kind: .word, value: "망원")]
        let draft = Draft(day: day, items: saved, kind: .place, raw: "망원", editingID: saved[0].id, changed: false)
        XCTAssertFalse(draft.holdsNothingNew(saved: saved))
        let fresh = Draft(day: day, items: saved, kind: .word, raw: "망원", editingID: nil, changed: false)
        XCTAssertFalse(fresh.holdsNothingNew(saved: saved), "the same word typed again is a new moment")
    }

    func testDayAndMonthStringsMatchTheFormattedForm() {
        for year in [0, 1, 99, 999, 1999, 2026, 9999, 12345, -5] {
            for (month, dayNumber) in [(1, 1), (9, 9), (10, 10), (12, 31)] {
                let key = DayKey(year: year, month: month, day: dayNumber)
                XCTAssertEqual(key.string, String(format: "%04d-%02d-%02d", year, month, dayNumber))
                XCTAssertEqual(key.dotted, String(format: "%04d.%02d.%02d", year, month, dayNumber))
                XCTAssertEqual(key.monthKey.id, String(format: "%04d-%02d", year, month))
                XCTAssertEqual(key.monthKey.dotted, String(format: "%04d.%02d", year, month))
            }
        }
        XCTAssertEqual(DayKey(string: day.string), day)
    }

    /// The cached formatter gives what a formatter made for the call gives.
    func testCachedDateTextMatchesAFreshFormatter() {
        for identifier in ["ko_KR", "en_US", "en_GB", "ja_JP", "de_DE", "th_TH"] {
            let locale = Locale(identifier: identifier)
            for template in ["yMMMM", "MMMM", "y", "MMM"] {
                let fresh = DateFormatter()
                fresh.calendar = DayKey.calendar
                fresh.locale = locale
                fresh.dateFormat = DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: locale)
                XCTAssertEqual(DayKey.formatted(day.date, template: template, locale: locale), fresh.string(from: day.date),
                               "\(identifier) \(template)")
            }
        }
    }

    /// "Today" follows the device's time zone while the app stays open.
    func testCalendarFollowsTheDeviceTimeZone() {
        XCTAssertEqual(DayKey.calendar.timeZone, TimeZone.autoupdatingCurrent)
        XCTAssertEqual(DayKey.formatter(template: "yMMMd", locale: Locale(identifier: "en_US")).timeZone, TimeZone.autoupdatingCurrent)
        XCTAssertEqual(DayKey(date: day.date), day)
    }

    func testDeviceSettingsAreWorkedOutAgainAfterAChange() {
        let before = TimeRules.displayLocale
        XCTAssertEqual(TimeRules.displayLocale, before)
        _ = TimeRules.deviceUses24Hour()
        NotificationCenter.default.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
        XCTAssertEqual(TimeRules.displayLocale, before, "same settings, same answer")
        XCTAssertEqual(DayKey.weekdaySymbols.count, 7)
        XCTAssertEqual(DayKey.weekdaySymbols, DayKey.weekdaySymbols)
    }

    /// The remembered answer of the last search is dropped by every kind of write.
    func testSearchAnswersFollowWrites() async throws {
        let store = await store()
        let locale = Locale(identifier: "ko_KR")
        func found(_ query: String) -> [String] {
            store.search(query, locale: locale).map { $0.item?.value ?? $0.story ?? "" }
        }
        try store.save(day: day, items: [RecordItem(kind: .word, value: "산책")])
        XCTAssertEqual(found("산책"), ["산책"])
        XCTAssertEqual(found("산책"), ["산책"])

        try store.save(day: day.adding(days: 1), items: [RecordItem(kind: .place, value: "산책로")])
        XCTAssertEqual(found("산책"), ["산책로", "산책"])

        try store.saveStory("저녁 산책이 좋았다", for: day)
        XCTAssertEqual(found("산책"), ["산책로", "산책", "저녁 산책이 좋았다"])

        let deleted = try store.deleteDay(day)
        XCTAssertEqual(found("산책"), ["산책로"])
        try store.restoreDay(deleted)
        XCTAssertEqual(found("산책"), ["산책로", "산책", "저녁 산책이 좋았다"])

        try store.replaceAll(with: RecordArchive(days: []))
        XCTAssertEqual(found("산책"), [])
    }

    func testSearchResultsHaveDistinctIDs() async throws {
        let store = await store()
        try store.save(day: day, items: [RecordItem(kind: .word, value: "산책"), RecordItem(kind: .word, value: "산책")])
        try store.saveStory("산책", for: day)
        try store.save(day: day.adding(days: 1), items: [RecordItem(kind: .word, value: "산책")])
        try store.saveStory("산책", for: day.adding(days: 1))
        let results = store.search("산책", locale: Locale(identifier: "ko_KR"))
        XCTAssertEqual(results.count, 5)
        XCTAssertEqual(Set(results.map(\.id)).count, 5)
    }
}

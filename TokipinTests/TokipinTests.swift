import XCTest
@testable import Tokipin

final class ValidatorTests: XCTestCase {
    func testTimeFormat() {
        XCTAssertEqual(ItemValidator.normalize(.time, "07:30"), .value("07:30"))
        XCTAssertEqual(ItemValidator.normalize(.time, "24:00"), .invalid)
        XCTAssertEqual(ItemValidator.normalize(.time, "7:30"), .invalid)
    }

    func testEmojiNeedsPictograph() {
        XCTAssertEqual(ItemValidator.normalize(.emoji, "🌧️"), .value("🌧️"))
        XCTAssertEqual(ItemValidator.normalize(.emoji, "🇰🇷"), .value("🇰🇷"))
        XCTAssertEqual(ItemValidator.normalize(.emoji, "비"), .invalid)
        XCTAssertEqual(ItemValidator.normalize(.emoji, "1"), .invalid)
    }

    func testWhitespaceIsEmpty() {
        XCTAssertEqual(ItemValidator.normalize(.word, "   "), .empty)
        XCTAssertEqual(ItemValidator.normalize(.place, " 연남동 "), .value("연남동"))
    }
}

final class DayKeyTests: XCTestCase {
    func testLabelsAndWeeks() {
        let day = DayKey(year: 2026, month: 11, day: 25)
        XCTAssertEqual(day.label(locale: Locale(identifier: "ko")), "2026.11.25(수)")
        XCTAssertEqual(day.weekStart(firstWeekday: 1), DayKey(year: 2026, month: 11, day: 22))
        XCTAssertEqual(DayKey(string: "2026-11-25"), day)
        XCTAssertEqual(MonthKey(year: 2026, month: 11).weeks(firstWeekday: 1).count, 5)
        XCTAssertEqual(MonthKey(year: 2026, month: 12).adding(months: 1), MonthKey(year: 2027, month: 1))
    }
}

@MainActor
final class EditorModelTests: XCTestCase {
    func testCommitKeepsOrderAndEditsInPlace() {
        let model = EditorModel(day: .today, items: [], draft: nil)
        model.raw = "첫서리"; XCTAssertTrue(model.commitRaw())
        model.setKind(.time); model.raw = "07:15"; model.commitRaw()
        model.setKind(.place); model.raw = "창가 자리"; model.commitRaw()
        XCTAssertEqual(model.items.map(\.value), ["첫서리", "07:15", "창가 자리"])

        model.edit(model.items[0])
        model.raw = "살구잼"
        model.commitRaw()
        XCTAssertEqual(model.items.map(\.value), ["살구잼", "07:15", "창가 자리"])
    }

    func testInvalidInputBlocksKindSwitch() {
        let model = EditorModel(day: .today, items: [], draft: nil)
        model.setKind(.emoji)
        model.raw = "abc"
        model.setKind(.word)
        XCTAssertEqual(model.kind, .emoji)
        XCTAssertNotNil(model.notice)
    }

    func testDeleteAndUndoRestoresOrder() {
        let items = ["귤", "서울숲", "🧣"].map { RecordItem(kind: .word, value: $0) }
        let model = EditorModel(day: .today, items: items, draft: nil)
        model.delete(ids: [items[1].id, items[2].id])
        XCTAssertEqual(model.items.map(\.value), ["귤"])
        model.undoDelete()
        XCTAssertEqual(model.items.map(\.value), ["귤", "서울숲", "🧣"])
    }
}

@MainActor
final class RecordStoreTests: XCTestCase {
    private func makeStore() -> RecordStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return RecordStore(directory: dir, defaults: UserDefaults(suiteName: UUID().uuidString)!)
    }

    func testSaveReloadSearchAndDeleteDay() async throws {
        let store = makeStore()
        await store.load()
        XCTAssertTrue(store.isFirstLaunch)
        let day = DayKey(year: 2026, month: 11, day: 25)
        try store.save(day: day, items: [RecordItem(kind: .word, value: "살구잼"), RecordItem(kind: .place, value: "연남동")])

        // Korean names and dates whatever language the test host runs in.
        let korean: (ItemKind) -> String = { ["word": "단어", "emoji": "이모지", "place": "장소", "time": "시간"][$0.rawValue]! }
        XCTAssertEqual(store.search("장소", locale: Locale(identifier: "ko"), kindLabel: korean).map(\.item?.value), ["연남동"])
        XCTAssertEqual(store.search("11.25").count, 2)
        XCTAssertEqual(store.search("남극").count, 0)

        let removed = try store.deleteDay(day)
        XCTAssertTrue(store.isEmpty)
        try store.restoreDay(removed)
        XCTAssertEqual(store.items(on: day).map(\.value), ["살구잼", "연남동"])
    }

    func testFailedWriteKeepsPreviousState() async throws {
        let store = makeStore()
        await store.load()
        let day = DayKey.today
        try store.save(day: day, items: [RecordItem(kind: .word, value: "귤")])
        store.simulateWriteFailure = true
        XCTAssertThrowsError(try store.save(day: day, items: []))
        XCTAssertEqual(store.items(on: day).map(\.value), ["귤"])
    }
}

import JavaScriptCore

@MainActor
final class SampleRecordsTests: XCTestCase {
    /// The web repo: TEST_RUNNER_TOKIPIN_WEB_DIR (e.g. `git -C ../tokipin archive origin/main`), else ../tokipin.
    private var web: URL {
        if let dir = ProcessInfo.processInfo.environment["TOKIPIN_WEB_DIR"] { return URL(fileURLWithPath: dir) }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("tokipin")
    }

    /// Web locale tags and the app's localization ids.
    private let languages = ["ko": "ko", "en": "en", "ja": "ja", "de": "de", "fr": "fr", "id": "id", "vi": "vi", "tr": "tr",
                             "ru": "ru", "hi": "hi", "th": "th", "pt-BR": "pt-BR", "es-ES": "es", "es-419": "es-419",
                             "zh-Hans": "zh-Hans", "zh-Hant-TW": "zh-Hant", "zh-Hant-HK": "zh-HK"]

    /// Runs the homepage's own trial.js with a language's scene file and returns TokipinTrial.
    private func webTrial(_ tag: String) throws -> JSValue {
        let context = try XCTUnwrap(JSContext())
        context.exceptionHandler = { _, error in XCTFail("JS: \(String(describing: error))") }
        let samples = try String(contentsOf: web.appendingPathComponent("locales/samples/\(tag).json"), encoding: .utf8)
        context.evaluateScript("""
            var window = this; var document = { documentElement: { lang: '\(tag)' }, addEventListener: function(){}, hidden: false };
            window.addEventListener = function(){}; window.setTimeout = function(){ return 0 }; window.clearTimeout = function(){};
            window.TokipinI18n = { samples: \(samples) };
            """)
        for file in ["trial-content.js", "trial.js"] {
            context.evaluateScript(try String(contentsOf: web.appendingPathComponent(file), encoding: .utf8))
        }
        return try XCTUnwrap(context.objectForKeyedSubscript("TokipinTrial"))
    }

    /// Every language: the app generates the web's days, items, ids, stories and today's starter.
    func testMatchesHomepageTrial() throws {
        for (tag, language) in languages.sorted(by: { $0.key < $1.key }) {
            let trial = try webTrial(tag)
            let pack = SampleGenerator.pack(for: language)
            let today = try XCTUnwrap(DayKey(string: trial.objectForKeyedSubscript("today").toString()))
            let archive = SampleGenerator.archive(today: today, pack: pack)
            let webDates = trial.invokeMethod("dates", withArguments: []).toArray() as? [String] ?? []
            XCTAssertEqual(archive.days.map(\.date.string), webDates, tag)
            XCTAssertGreaterThan(webDates.count, 900)
            var stories = 0
            for day in archive.days {
                let key = day.date.string
                let webItems = trial.invokeMethod("get", withArguments: [key]).toArray() as? [[String: Any]] ?? []
                XCTAssertEqual(day.items.map(\.kind.rawValue), webItems.map { $0["kind"] as? String ?? "" }, "\(tag) \(key)")
                XCTAssertEqual(day.items.map(\.value), webItems.map { $0["value"] as? String ?? "" }, "\(tag) \(key)")
                XCTAssertEqual(day.items.map { $0.id.uuidString.lowercased() }, webItems.map { $0["id"] as? String ?? "" }, "\(tag) \(key)")
                XCTAssertEqual(day.story ?? "", trial.invokeMethod("story", withArguments: [key]).toString(), "\(tag) \(key)")
                if day.story != nil { stories += 1 }
                for item in day.items {
                    XCTAssertEqual(ItemValidator.normalize(item.kind, item.value), .value(item.value), "\(tag) \(key) \(item.value)")
                }
                if let story = day.story { XCTAssertEqual(DayStory.clean(story), story, "\(tag) \(key)") }
            }
            XCTAssertGreaterThan(stories, 30, tag)
            let starter = trial.invokeMethod("startingItems", withArguments: []).toArray() as? [[String: Any]] ?? []
            if archive.days.last?.date != today {
                XCTAssertEqual(SampleGenerator.items(for: today, pack: pack, starter: true).map(\.value),
                               starter.map { $0["value"] as? String ?? "" }, tag)
            }
        }
    }

    /// The tour's 이야기 step needs a story in today's month (once its first sample day passed) and the last.
    func testEveryMonthStartsWithAStoryDay() throws {
        let pack = SampleGenerator.pack(for: "ko")
        let today = DayKey(year: 2026, month: 12, day: 5)
        let archive = SampleGenerator.archive(today: today, pack: pack)
        let byMonth = Dictionary(grouping: archive.days, by: \.date.monthKey)
        for (month, days) in byMonth where month != SampleGenerator.firstDay(today: today).monthKey {
            let first = try XCTUnwrap(days.min { $0.date < $1.date })
            XCTAssertEqual(first.items.map(\.kind), [.word, .emoji, .place, .time], "\(month)")
            XCTAssertNotNil(first.story, "\(month)")
        }
        // The app's sample set is the web's file for every language.
        XCTAssertEqual(Set(SampleGenerator.packs.keys), Set(languages.values))
        for (_, pack) in SampleGenerator.packs {
            XCTAssertEqual(Set(pack.scenes.keys), Set(SampleGenerator.sceneOrder))
            XCTAssertEqual(Set(pack.stories.keys), Set(SampleGenerator.storyScenes))
        }
    }
}

import XCTest
@testable import Tokipin

@MainActor
final class RecordImportTests: XCTestCase {
    private let first = "00000000-0000-4000-8000-000000000001"
    private let second = "00000000-0000-4000-8000-000000000002"
    private let third = "a0000000-0000-4000-8000-000000000003"
    private let localDate = "2024-02-29"
    private let now = "2026-02-28T00:00:00Z"

    private func entry(_ id: String, _ value: String, _ kind: String = "word") -> String {
        #"{"id":"\#(id)","kind":"\#(kind)","value":"\#(value)"}"#
    }

    private func day(_ date: String, _ entries: [String], _ stamp: String? = nil) -> String {
        #"{"date":"\#(date)","updatedAt":"\#(stamp ?? now)","items":[\#(entries.joined(separator: ","))]}"#
    }

    private func backup(_ days: [String]) throws -> RecordImport {
        try RecordImport(data: Data(#"{"version":1,"days":[\#(days.joined(separator: ","))]}"#.utf8))
    }

    func testMergeUsesUUIDOrderAndNewestInstantAndSurvivesReload() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = RecordStore(directory: dir, defaults: defaults)
        await store.load()
        let localStamp = "2026-03-01T00:00:00.123456789+09:00"
        let incomingStamp = "2026-02-28T15:00:00.123456788Z"
        let local = try backup([day(localDate, [entry(third.uppercased(), "local")], localStamp)])
        _ = try store.importRecords(local, commit: true)
        let future = "2080-01-01"
        let file = try backup([day(localDate, [entry(third, "conflict"), entry(second, "16:20", "time")], incomingStamp),
                               day(future, [entry(first, " 🌱 ", "emoji")], incomingStamp)])
        let preview = try store.importRecords(file, commit: false)
        XCTAssertEqual(preview, RecordImportSummary(added: 2, existing: 1))
        XCTAssertEqual(store.records.count, 1)
        XCTAssertEqual(try store.importRecords(file, commit: true), preview)
        let restored = RecordStore(directory: dir, defaults: defaults)
        await restored.load()
        let data = try restored.exportData()
        let exported = try JSONDecoder().decode(RecordArchive.self, from: data)
        XCTAssertEqual(exported.days.map { $0.date.string }, [localDate, future])
        XCTAssertEqual(exported.days.map(\.updatedAt), [localStamp, incomingStamp])
        XCTAssertEqual(exported.days[0].items.map(\.value), ["local", "16:20"])
        XCTAssertEqual(exported.days[1].items.map(\.value), [" 🌱 "])
        XCTAssertEqual(restored.search("16:20").count, 1)
        restored.simulateWriteFailure = true
        XCTAssertEqual(try restored.importRecords(RecordImport(data: data), commit: true),
                       RecordImportSummary(added: 0, existing: 3))
    }

    func testConfirmationRechecksDraftsAndStoreAndDoesNotPartiallyWrite() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = RecordStore(directory: dir, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.load()
        let date = try XCTUnwrap(DayKey(string: localDate))
        let file = try backup([day(localDate, [entry(first, "local duplicate"), entry(second, "draft day")]),
                               day("2024-03-01", [entry(third, "other day")])])
        XCTAssertEqual(try store.importRecords(file, commit: false).added, 3)
        let saved = RecordItem(id: try XCTUnwrap(UUID(uuidString: first)), kind: .word, value: "original")
        try store.save(day: date, items: [saved])
        store.updateDraft(Draft(day: date, items: [saved], kind: .word, raw: "editing", changed: true), for: date)
        let before = try Data(contentsOf: dir.appendingPathComponent("records.json"))
        store.simulateWriteFailure = true
        XCTAssertThrowsError(try store.importRecords(file, commit: true))
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("records.json")), before)
        XCTAssertEqual(store.records.count, 1)
        store.simulateWriteFailure = false
        XCTAssertEqual(try store.importRecords(file, commit: true), RecordImportSummary(added: 1, existing: 1, draft: 1))
        XCTAssertEqual(store.records[date], [saved])
        XCTAssertEqual(store.draft(for: date)?.raw, "editing")
        XCTAssertEqual(try store.importRecords(backup([]), commit: true).added, 0)
        XCTAssertEqual(try store.importRecords(backup([day(localDate, [])]), commit: true).added, 0)
    }

    func testSharedWebAndAndroidInteropFixture() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "interop-v1", withExtension: "json"))
        let file = try RecordImport(data: Data(contentsOf: url))
        func emptyStore() async -> RecordStore {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let store = RecordStore(directory: dir, defaults: UserDefaults(suiteName: UUID().uuidString)!)
            await store.load()
            return store
        }
        let empty = await emptyStore()
        XCTAssertEqual(try empty.importRecords(file, commit: true), RecordImportSummary(added: 5))
        XCTAssertEqual(try empty.importRecords(file, commit: true), RecordImportSummary(existing: 5))
        let mixed = await emptyStore()
        let day = file.days[0]
        var edited = day.items[0]
        edited.value = "my own edit"
        try mixed.save(day: day.date, items: [edited])
        let draftDay = file.days[1].date
        mixed.updateDraft(Draft(day: draftDay, items: [], kind: .word, raw: "work in progress", changed: true), for: draftDay)
        XCTAssertEqual(try mixed.importRecords(file, commit: true), RecordImportSummary(added: 3, existing: 1, draft: 1))
        XCTAssertEqual(mixed.records[day.date]?.first?.value, edited.value)
        XCTAssertNil(mixed.records[draftDay])
        XCTAssertEqual(mixed.draft(for: draftDay)?.raw, "work in progress")
    }

    func testInvalidStoredTimestampKeepsOriginalJournalInRecovery() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("records.json")
        let broken = Data(#"{"version":1,"days":[{"date":"2024-02-29","items":[],"updatedAt":"yesterday"}]}"#.utf8)
        try broken.write(to: file)
        let store = RecordStore(directory: dir, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.load()
        XCTAssertEqual(store.state, .failed)
        XCTAssertThrowsError(try store.importRecords(backup([]), commit: true))
        XCTAssertEqual(try Data(contentsOf: file), broken)
    }

    func testWholeFileValidation() throws {
        let word = entry(first, "hello")
        let canonical = day(localDate, [word], "2024-02-29T01:02:03.123456789-03:30")
        XCTAssertNoThrow(try backup([canonical]))
        XCTAssertNoThrow(try backup([day("2000-02-29", [], "2000-02-29T23:59:59+18:00")]))
        for invalidDay in ["2023-02-29", "2024-04-31", "0000-01-01", "24-01-01", "2024-2-09", "2024-02-29 "] {
            XCTAssertThrowsError(try backup([day(invalidDay, [])]), invalidDay)
        }
        for invalidStamp in ["2023-02-29T01:02:03Z", "2024-02-29T01:02:03", "2024-02-29T24:00:00Z",
                             "2024-02-29T01:02:03.1234567890Z", "2024-02-29T01:02:03+18:01"] {
            XCTAssertThrowsError(try backup([day(localDate, [], invalidStamp)]), invalidStamp)
        }
        for invalid in [entry(second, "   "), entry("bad", "a"), entry(second + "extra", "a"),
                        entry(second, "25:00", "time"), entry(second, "1:09", "time"), entry(second, "x", "future-kind")] {
            XCTAssertThrowsError(try backup([canonical, day("2024-03-01", [invalid])]))
        }
        XCTAssertThrowsError(try backup([canonical, day(localDate, [])]))
        XCTAssertThrowsError(try backup([canonical, day("2024-03-01", [word])]))
        for invalid in [#"{"days":[]}"#, #"{"version":2,"days":[]}"#, #"{"version":true,"days":[]}"#, #"{"version":1}"#] {
            XCTAssertThrowsError(try RecordImport(data: Data(invalid.utf8)))
        }
    }
}

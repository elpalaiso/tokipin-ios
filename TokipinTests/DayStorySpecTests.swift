import XCTest
@testable import Tokipin

/// UX v0.8 이야기 groups, against `DayStory` and `RecordStore` (the port of
/// ../tokipin/native-spec/v0.8/day-story.cjs). The file is the one `NativeUXSpecTests` pins.
@MainActor
final class DayStorySpecTests: XCTestCase {
    static let groups: Set<String> = [
        "storyEntry", "storyCounter", "storyInput", "storyCommit", "storyBack", "storyEditorHeader",
        "storyDeleteSheet", "storySearch", "storySnippet", "storyImport", "storyExport",
    ]

    private static var cached: [String: Any]?
    private func spec() throws -> [String: Any] {
        if let cached = Self.cached { return cached }
        let data = try Data(contentsOf: NativeUXSpecTests.specURL)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        Self.cached = json
        return json
    }

    private func cases(_ group: String) throws -> [(id: String, given: [String: Any], expected: [String: Any])] {
        let tests = try XCTUnwrap(spec()["tests"] as? [[String: Any]])
        let found = tests.filter { $0["group"] as? String == group }.map {
            ($0["id"] as? String ?? "?", $0["given"] as? [String: Any] ?? [:], $0["expected"] as? [String: Any] ?? [:])
        }
        XCTAssertFalse(found.isEmpty, "No cases for \(group)")
        return found
    }

    private func string(_ value: Any?) -> String? { value as? String }
    private func number(_ value: Any?) -> CGFloat { CGFloat((value as? NSNumber)?.doubleValue ?? 0) }
    private func day(_ value: Any?) -> DayKey { DayKey(string: value as? String ?? "")! }

    func testConstantsMatchTheDocument() throws {
        let story = try XCTUnwrap(spec()["dayStory"] as? [String: Any])
        XCTAssertEqual(story["maxLength"] as? Int, DayStory.maxLength)
        XCTAssertEqual(story["counterFrom"] as? Int, DayStory.counterFrom)
        XCTAssertEqual(story["snippetLead"] as? Int, DayStory.snippetLead)
        XCTAssertEqual(number(story["textSize"]), DayStory.textSize)
        XCTAssertEqual(number(story["lineHeight"]), DayStory.lineHeight)
        XCTAssertEqual(number(story["gapAfterLastMoment"]), DayStory.gapAfterLastMoment)
        XCTAssertEqual((story["storyTextOpacity"] as? NSNumber)?.doubleValue, DayStory.storyOpacity)
        XCTAssertEqual((story["promptTextOpacity"] as? NSNumber)?.doubleValue, DayStory.promptOpacity)
    }

    func testEntryCases() throws {
        for c in try cases("storyEntry") {
            let entry = DayStory.entry(itemCount: c.given["itemCount"] as? Int ?? 0, story: string(c.given["story"]), draft: string(c.given["storyDraft"]))
            XCTAssertEqual(entry.row.rawValue, c.expected["row"] as? String, c.id)
            XCTAssertEqual(entry.opens?.rawValue, string(c.expected["opens"]), c.id)
        }
    }

    func testCounterCases() throws {
        for c in try cases("storyCounter") {
            let counter = DayStory.counter(string(c.given["text"])!)
            XCTAssertEqual(counter.count, c.expected["count"] as? Int, c.id)
            XCTAssertEqual(counter.visible, c.expected["visible"] as? Bool, c.id)
            XCTAssertEqual(counter.atLimit, c.expected["atLimit"] as? Bool, c.id)
            XCTAssertEqual(counter.over, c.expected["over"] as? Bool, c.id)
        }
    }

    func testInputCases() throws {
        for c in try cases("storyInput") {
            let result = DayStory.input(string(c.given["text"])!, insert: string(c.given["insert"])!)
            XCTAssertEqual(result.text, string(c.expected["text"]), c.id)
            XCTAssertEqual(result.truncated, c.expected["truncated"] as? Bool, c.id)
            // The text view's path (an edit found from the old and new text) agrees.
            let old = DayStory.normalizeLineBreaks(string(c.given["text"])!)
            XCTAssertEqual(DayStory.applyEdit(old: old, new: old + string(c.given["insert"])!).text, string(c.expected["text"]), c.id)
        }
    }

    func testCommitCases() throws {
        for c in try cases("storyCommit") {
            let commit = DayStory.commit(string(c.given["text"])!, saved: string(c.given["saved"]))
            XCTAssertEqual(commit.action.rawValue, c.expected["action"] as? String, c.id)
            XCTAssertEqual(commit.story, string(c.expected["story"]), c.id)
            XCTAssertEqual(commit.clearDraft, c.expected["clearDraft"] as? Bool, c.id)
            XCTAssertEqual(commit.touchUpdatedAt, c.expected["touchUpdatedAt"] as? Bool, c.id)
        }
    }

    func testBackCases() throws {
        for c in try cases("storyBack") {
            XCTAssertEqual(DayStory.back(string(c.given["text"])!, saved: string(c.given["saved"])), string(c.expected["draft"]), c.id)
        }
    }

    func testEditorHeaderCases() throws {
        for c in try cases("storyEditorHeader") {
            let g = c.given, e = c.expected
            let layout = ScreenChrome.editorHeader(
                width: number(g["width"]), hasSelectableItems: false,
                capsuleWidth: g["capsuleWidth"].map { number($0) } ?? ScreenChrome.dateCapsuleWidth,
                capsuleMinWidth: g["capsuleMinWidth"].map { number($0) })
            let capsule = try XCTUnwrap(e["dateCapsule"] as? [String: Any], c.id)
            XCTAssertEqual(DateHeader.editor(day(g["day"])), e["title"] as? String, c.id)
            XCTAssertEqual(layout.dateCapsuleX, number(capsule["x"]), accuracy: 0.001, c.id)
            XCTAssertEqual(layout.dateCapsuleWidth, number(capsule["width"]), accuracy: 0.001, c.id)
            XCTAssertEqual(layout.dateCapsuleRow, capsule["row"] as? Int, c.id)
            XCTAssertNil(layout.more, c.id)
            XCTAssertTrue(e["more"] is NSNull, c.id)
            XCTAssertEqual(layout.check, number(e["check"]), accuracy: 0.001, c.id)
            // No date picker and no moment tools on the writing screen.
            XCTAssertEqual(e["datePicker"] as? Bool, false, c.id)
            XCTAssertEqual(e["tools"] as? Bool, false, c.id)
        }
    }

    func testDeleteSheetCases() throws {
        for c in try cases("storyDeleteSheet") {
            let g = c.given, e = c.expected
            let story = string(g["story"]), draft = string(g["storyDraft"])
            let lastMoment = g["reason"] as? String == "lastMoment"
            let confirm = lastMoment ? DayStory.lastMomentAsks(story: story, draft: draft) : true
            XCTAssertEqual(confirm, e["confirm"] as? Bool, c.id)
            guard confirm else { continue }
            let label: DayStory.DeleteLabel = lastMoment ? .momentsAndStory : DayStory.deleteDayLabel(story: story)
            let buttons = try XCTUnwrap(e["buttons"] as? [[String: Any]], c.id)
            XCTAssertEqual(label.rawValue, buttons[0]["label"] as? String, c.id)
            XCTAssertEqual(g["count"] as? Int, buttons[0]["count"] as? Int, c.id)
            XCTAssertEqual(number(buttons[0]["height"]), ScreenChrome.deleteButtonHeight, c.id)
            XCTAssertEqual(number(buttons[1]["height"]), ScreenChrome.cancelButtonHeight, c.id)
            XCTAssertEqual(DateHeader.editor(day(g["day"])), e["title"] as? String, c.id)
        }
    }

    func testSnippetCases() throws {
        for c in try cases("storySnippet") {
            XCTAssertEqual(DayStory.snippet(string(c.given["story"])!, query: string(c.given["query"])!, locale: Locale(identifier: "ko")),
                           string(c.expected["text"]), c.id)
        }
    }

    // MARK: Store

    private func makeStore() async throws -> RecordStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        let store = RecordStore(directory: directory, defaults: defaults)
        await store.load()
        if store.state != .loaded { try store.replaceAll(with: RecordArchive(days: [])) }
        return store
    }

    /// The cases name moments "a", "b", …; each gets a fixed UUID.
    private func uuid(_ name: String) -> UUID {
        let hex = name.unicodeScalars.map { String(format: "%02x", $0.value) }.joined()
        return UUID(uuidString: "00000000-0000-0000-0000-" + String(repeating: "0", count: max(0, 12 - hex.count)) + hex)!
    }

    func testSearchCases() async throws {
        let korean: (ItemKind) -> String = { ["word": "단어", "emoji": "이모지", "place": "장소", "time": "시간"][$0.rawValue]! }
        for c in try cases("storySearch") {
            let store = try await makeStore()
            let days = try XCTUnwrap(c.given["days"] as? [[String: Any]])
            try store.replaceAll(with: RecordArchive(days: days.map { d in
                let items = (d["items"] as? [[String: Any]] ?? []).map {
                    RecordItem(kind: ItemKind(rawValue: $0["kind"] as! String)!, value: $0["value"] as! String)
                }
                return RecordArchive.Day(date: day(d["date"]), items: items, updatedAt: "2026-12-01T00:00:00Z", story: string(d["story"]))
            }))
            let found = store.search(string(c.given["query"])!, locale: Locale(identifier: "ko"), kindLabel: korean, storyLabel: "이야기")
            let shaped: [[String: String]] = found.map { result in
                if let item = result.item { return ["date": result.day.string, "kind": item.kind.rawValue, "value": item.value] }
                return ["date": result.day.string, "kind": "story", "text": result.story ?? ""]
            }
            let expected = try XCTUnwrap(c.expected["results"] as? [[String: String]], c.id)
            XCTAssertEqual(shaped, expected, c.id)
        }
    }

    func testImportCases() async throws {
        for c in try cases("storyImport") {
            let store = try await makeStore()
            let device = c.given["device"] as? [[String: Any]] ?? []
            try store.replaceAll(with: RecordArchive(days: device.compactMap { d in
                let ids = d["items"] as? [String] ?? []
                guard !ids.isEmpty else { return nil }
                return RecordArchive.Day(date: day(d["date"]), items: ids.map { RecordItem(id: uuid($0), kind: .word, value: $0) },
                                         updatedAt: "2026-01-01T00:00:00Z", story: string(d["story"]))
            }))
            for d in device {
                let date = day(d["date"])
                if d["itemDraft"] as? Bool == true {
                    store.updateDraft(Draft(day: date, items: store.items(on: date), kind: .word, raw: "쓰는 중", editingID: nil, changed: true), for: date)
                }
                if let draft = string(d["storyDraft"]) { store.updateStoryDraft(draft, for: date) }
            }
            let file: [String: Any] = ["version": 1, "days": (c.given["file"] as? [[String: Any]] ?? []).map { d -> [String: Any] in
                var out: [String: Any] = [
                    "date": d["date"]!, "updatedAt": "2026-02-01T00:00:00Z",
                    "items": (d["items"] as? [String] ?? []).map { ["id": uuid($0).uuidString, "kind": "word", "value": $0] },
                ]
                if d.keys.contains("story") { out["story"] = d["story"]! }
                return out
            }]
            let accepted = c.expected["accepted"] as? Bool ?? false
            let backup: RecordImport
            do {
                backup = try RecordImport(data: JSONSerialization.data(withJSONObject: file))
            } catch {
                XCTAssertFalse(accepted, "\(c.id): refused \(error)")
                continue
            }
            XCTAssertTrue(accepted, "\(c.id): accepted")
            let expected = try XCTUnwrap(c.expected["summary"] as? [String: Int], c.id)
            let summary = try store.importRecords(backup, commit: true)
            XCTAssertEqual(summary.added, expected["added"], c.id)
            XCTAssertEqual(summary.existing, expected["existing"], c.id)
            XCTAssertEqual(summary.draft, expected["draft"], c.id)
            XCTAssertEqual(summary.stories, expected["stories"], c.id)
            XCTAssertEqual(summary.addsSomething, c.expected["worthConfirming"] as? Bool, c.id)
            let stories = try XCTUnwrap(c.expected["stories"] as? [String: String], c.id)
            for (date, text) in stories { XCTAssertEqual(store.story(on: day(date)), text, c.id) }
            // Nothing else gained a story it did not have.
            for d in c.given["file"] as? [[String: Any]] ?? [] where stories[d["date"] as! String] == nil {
                let before = device.first { $0["date"] as? String == d["date"] as? String }.flatMap { string($0["story"]) }
                XCTAssertEqual(store.story(on: day(d["date"])), before, c.id)
            }
        }
    }

    func testExportCases() throws {
        for c in try cases("storyExport") {
            let g = c.given
            let encoded = try JSONEncoder().encode(RecordArchive.Day(date: day(g["date"]), items: [], updatedAt: string(g["updatedAt"])!, story: string(g["story"])))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            let expected = try XCTUnwrap(c.expected["day"] as? [String: Any], c.id)
            XCTAssertEqual(Set(object.keys), Set(expected.keys), c.id)
            XCTAssertEqual(object["story"] as? String, expected["story"] as? String, c.id)
        }
    }

    // MARK: Store behaviour around the cases

    func testStoryGoesWithTheDayAndComesBackWithUndo() async throws {
        let store = try await makeStore()
        let date = DayKey(string: "2026-11-25")!
        try store.save(day: date, items: [RecordItem(kind: .word, value: "살구잼")])
        try store.saveStory("볕이 좋았다.", for: date)
        store.updateStoryDraft("볕이 좋았다. 귤도", for: date)
        let deleted = try store.deleteDay(date)
        XCTAssertNil(store.story(on: date))
        XCTAssertNil(store.storyDraft(for: date))
        try store.restoreDay(deleted)
        XCTAssertEqual(store.story(on: date), "볕이 좋았다.")
        XCTAssertEqual(store.storyDraft(for: date), "볕이 좋았다. 귤도")
    }

    func testStoryAndDraftSurviveARelaunch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        let store = RecordStore(directory: directory, defaults: defaults)
        await store.load()
        if store.state != .loaded { try store.replaceAll(with: RecordArchive(days: [])) }
        let date = DayKey(string: "2026-11-25")!, other = DayKey(string: "2026-11-26")!
        try store.save(day: date, items: [RecordItem(kind: .word, value: "살구잼")])
        try store.save(day: other, items: [RecordItem(kind: .word, value: "귤")])
        try store.saveStory("첫 줄\n둘째 줄", for: date)
        store.updateStoryDraft("쓰다 만 글", for: other)
        let relaunched = RecordStore(directory: directory, defaults: defaults)
        await relaunched.load()
        XCTAssertEqual(relaunched.story(on: date), "첫 줄\n둘째 줄")
        XCTAssertEqual(relaunched.storyDraft(for: other), "쓰다 만 글")
        let exported = try XCTUnwrap(JSONSerialization.jsonObject(with: relaunched.exportData()) as? [String: Any])
        let days = try XCTUnwrap(exported["days"] as? [[String: Any]])
        XCTAssertEqual(days.first { $0["date"] as? String == "2026-11-25" }?["story"] as? String, "첫 줄\n둘째 줄")
        XCTAssertNil(days.first { $0["date"] as? String == "2026-11-26" }?["story"])
    }

    func testSavingAStoryTouchesUpdatedAtOnlyWhenItChanges() async throws {
        let store = try await makeStore()
        let date = DayKey(string: "2026-11-25")!
        try store.replaceAll(with: RecordArchive(days: [.init(date: date, items: [RecordItem(kind: .word, value: "a")], updatedAt: "2020-01-01T00:00:00Z")]))
        try store.saveStory(nil, for: date)
        XCTAssertEqual(store.updatedAt[date], "2020-01-01T00:00:00Z")
        try store.saveStory("글", for: date)
        XCTAssertNotEqual(store.updatedAt[date], "2020-01-01T00:00:00Z")
    }

    func testNoStoryOnADayWithoutMoments() async throws {
        let store = try await makeStore()
        let date = DayKey(string: "2026-11-25")!
        try store.saveStory("글", for: date)
        XCTAssertNil(store.story(on: date))
    }
}

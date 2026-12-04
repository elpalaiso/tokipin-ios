import XCTest
@testable import Tokipin

/// Saving, deleting and restoring records together with the per-day drafts that hold them.
/// Every case checks the in-memory store and a relaunched store reading the same files, so a change
/// that only reached the screen or only the file fails.
@MainActor
final class RecordCRUDTests: XCTestCase {
    private let day = DayKey(year: 2026, month: 11, day: 25)
    private let otherDay = DayKey(year: 2026, month: 11, day: 23)
    private var directory: URL!
    private var suite: String!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        suite = UUID().uuidString
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func store() async -> RecordStore {
        let store = RecordStore(directory: directory, defaults: UserDefaults(suiteName: suite)!)
        await store.load()
        return store
    }

    private func items(_ values: [(ItemKind, String)]) -> [RecordItem] {
        values.map { RecordItem(kind: $0.0, value: $0.1) }
    }

    private var saved: [RecordItem] = []

    /// 살구잼 · 연남동 · 🍊 on `day`, 산책 on `otherDay`.
    private func seeded() async throws -> RecordStore {
        let store = await store()
        saved = items([(.word, "살구잼"), (.place, "연남동"), (.emoji, "🍊")])
        try store.save(day: day, items: saved)
        try store.save(day: otherDay, items: items([(.word, "산책")]))
        return store
    }

    /// What the pencil + ‹ leaves behind: the whole saved day plus a new piece and typed text.
    private func keptDraft(extra: String = "창가 자리", raw: String = "") -> Draft {
        Draft(day: day, items: saved + items([(.word, extra)]), kind: .word, raw: raw, editingID: nil, changed: true)
    }

    // MARK: Create / update

    func testSaveCreatesUpdatesAndSurvivesRelaunch() async throws {
        let store = try await seeded()
        var edited = saved
        edited[1].value = "망원동"
        try store.save(day: day, items: edited + items([(.time, "16:20")]))
        let relaunched = await self.store()
        XCTAssertEqual(relaunched.items(on: day).map(\.value), ["살구잼", "망원동", "🍊", "16:20"])
        XCTAssertEqual(relaunched.items(on: day).map(\.id).prefix(3), edited.map(\.id).prefix(3), "ids stay stable across edits")
        XCTAssertEqual(relaunched.items(on: otherDay).map(\.value), ["산책"], "other days untouched")
    }

    func testSavingAnEmptyListRemovesOnlyThatDay() async throws {
        let store = try await seeded()
        try store.save(day: day, items: [])
        XCTAssertTrue(store.items(on: day).isEmpty)
        XCTAssertEqual(store.days(in: day.monthKey), [otherDay])
        let relaunched = await self.store()
        XCTAssertTrue(relaunched.items(on: day).isEmpty)
        XCTAssertEqual(relaunched.items(on: otherDay).map(\.value), ["산책"])
        XCTAssertEqual(relaunched.search("살구잼").count, 0, "search forgets deleted items")
    }

    func testFailedDeleteChangesNothing() async throws {
        let store = try await seeded()
        store.updateDraft(keptDraft(), for: day)
        store.simulateWriteFailure = true
        XCTAssertThrowsError(try store.deleteDay(day))
        XCTAssertEqual(store.items(on: day), saved)
        XCTAssertEqual(store.draft(for: day)?.items.count, 4, "the draft is left alone when the delete fails")
        store.simulateWriteFailure = false
        let relaunched = await self.store()
        XCTAssertEqual(relaunched.items(on: day), saved)
    }

    // MARK: Whole-day delete

    func testDeleteDayAndUndoRestoreOrderAndIndexes() async throws {
        let store = try await seeded()
        let deleted = try store.deleteDay(day)
        XCTAssertEqual(deleted.items, saved)
        XCTAssertTrue(store.items(on: day).isEmpty)
        XCTAssertEqual(store.days(in: day.monthKey), [otherDay])
        XCTAssertTrue(store.search("연남동").isEmpty)

        try store.restoreDay(deleted)
        XCTAssertEqual(store.items(on: day), saved, "same items, same ids, same order")
        XCTAssertEqual(store.days(in: day.monthKey), [otherDay, day], "1st at the top (UX v0.7)")
        XCTAssertEqual(store.search("연남동").count, 1)
        let relaunched = await self.store()
        XCTAssertEqual(relaunched.items(on: day), saved)
    }

    func testDeletingTheLastDayOfAMonthDropsTheMonth() async throws {
        let store = await store()
        let october = DayKey(year: 2026, month: 10, day: 3)
        try store.save(day: october, items: items([(.word, "가을")]))
        try store.save(day: day, items: items([(.word, "겨울")]))
        let deleted = try store.deleteDay(october)
        XCTAssertFalse(store.recordedMonths.contains(october.monthKey))
        XCTAssertEqual(store.earliestDay, day)
        try store.restoreDay(deleted)
        XCTAssertTrue(store.recordedMonths.contains(october.monthKey))
        XCTAssertEqual(store.earliestDay, october)
    }

    /// QA bug (2026-12-03): the pencil opens the whole saved day, so a draft kept with ‹ holds the
    /// saved items. Deleting the day left them in the draft: reopening the editor showed them again
    /// and ✓ saved them back. Figma 04 "삭제 범위": the saved items are deleted, the draft is not.
    func testDeleteDayTakesTheDeletedItemsOutOfTheKeptDraft() async throws {
        let store = try await seeded()
        store.updateDraft(keptDraft(raw: "16:2"), for: day)
        try store.deleteDay(day)

        let draft = try XCTUnwrap(store.draft(for: day), "new pieces and typed text are kept")
        XCTAssertEqual(draft.items.map(\.value), ["창가 자리"])
        XCTAssertEqual(draft.raw, "16:2")
        XCTAssertTrue(draft.changed)

        // What the editor opens with, and what its ✓ would save.
        let model = EditorModel(day: day, items: store.items(on: day), draft: store.draft(for: day))
        XCTAssertFalse(model.items.contains { saved.map(\.id).contains($0.id) })

        let relaunched = await self.store()
        XCTAssertEqual(relaunched.draft(for: day)?.items.map(\.value), ["창가 자리"])
        XCTAssertTrue(relaunched.items(on: day).isEmpty)
    }

    func testDeleteDayDropsADraftThatOnlyHeldTheSavedItems() async throws {
        let store = try await seeded()
        var reordered = saved
        reordered.swapAt(0, 2)
        store.updateDraft(Draft(day: day, items: reordered, kind: .word, raw: "", editingID: nil, changed: true), for: day)
        try store.deleteDay(day)
        XCTAssertNil(store.draft(for: day))
        XCTAssertNil(store.latestDraft, "the next launch does not reopen an empty editor")
        let relaunched = await self.store()
        XCTAssertNil(relaunched.draft(for: day))
    }

    func testDeleteDayKeepsTextBeingRewrittenAsANewPiece() async throws {
        let store = try await seeded()
        // Editing 연남동 into 망원 when the day is deleted.
        store.updateDraft(Draft(day: day, items: saved, kind: .place, raw: "망원", editingID: saved[1].id, changed: true), for: day)
        try store.deleteDay(day)
        let draft = try XCTUnwrap(store.draft(for: day))
        XCTAssertTrue(draft.items.isEmpty)
        XCTAssertEqual(draft.raw, "망원")
        XCTAssertNil(draft.editingID, "the edited item is gone: the text becomes a new piece")
        let model = EditorModel(day: day, items: [], draft: draft)
        XCTAssertEqual(model.itemsForSaving()?.map(\.value), ["망원"])
    }

    func testDeleteDayLeavesOtherDaysDrafts() async throws {
        let store = try await seeded()
        let other = Draft(day: otherDay, items: items([(.word, "산책")]), kind: .word, raw: "더", editingID: nil, changed: true)
        store.updateDraft(other, for: otherDay)
        store.updateDraft(keptDraft(), for: day)
        try store.deleteDay(day)
        XCTAssertEqual(store.draft(for: otherDay)?.items, other.items)
        XCTAssertEqual(store.draft(for: otherDay)?.raw, "더")
    }

    func testUndoRestoresTheDraftAsItWas() async throws {
        let store = try await seeded()
        let draft = keptDraft(raw: "공원")
        store.updateDraft(draft, for: day)
        let deleted = try store.deleteDay(day)
        try store.restoreDay(deleted)
        XCTAssertEqual(store.items(on: day), saved)
        XCTAssertEqual(store.draft(for: day)?.items, draft.items)
        XCTAssertEqual(store.draft(for: day)?.raw, "공원")
        let relaunched = await self.store()
        XCTAssertEqual(relaunched.draft(for: day)?.items, draft.items)
    }

    func testUndoKeepsADraftWrittenAfterTheDelete() async throws {
        let store = try await seeded()
        store.updateDraft(keptDraft(), for: day)
        let deleted = try store.deleteDay(day)
        // Written in the editor between the delete and 실행 취소.
        let newer = Draft(day: day, items: items([(.word, "새 조각")]), kind: .word, raw: "더", editingID: nil, changed: true)
        store.updateDraft(newer, for: day)
        try store.restoreDay(deleted)
        XCTAssertEqual(store.items(on: day), saved)
        let draft = try XCTUnwrap(store.draft(for: day))
        XCTAssertEqual(draft.items.map(\.value), saved.map(\.value) + ["새 조각"], "newer writing stays, after the restored items")
        XCTAssertEqual(draft.raw, "더")

        // Review of PR 11: the draft holds the whole day, so without the restored items the
        // editor's ✓ deleted what 실행 취소 had just brought back.
        let model = EditorModel(day: day, items: store.items(on: day), draft: store.draft(for: day))
        XCTAssertEqual(model.itemsForSaving()?.map(\.value), saved.map(\.value) + ["새 조각", "더"])
        let relaunched = await self.store()
        XCTAssertEqual(relaunched.draft(for: day)?.items.map(\.value), saved.map(\.value) + ["새 조각"])
    }

    /// Opening and closing the editor writes the same draft again: only `savedAt` moves.
    func testUndoRestoresTheDraftTheEditorOnlyResaved() async throws {
        let store = try await seeded()
        let draft = keptDraft(raw: "공원")
        store.updateDraft(draft, for: day)
        let deleted = try store.deleteDay(day)
        store.updateDraft(try XCTUnwrap(store.draft(for: day)), for: day)
        try store.restoreDay(deleted)
        XCTAssertEqual(store.draft(for: day)?.items, draft.items)
        XCTAssertEqual(store.draft(for: day)?.raw, "공원")
    }

    func testUndoPutsTheItemsBackIntoADraftStartedOnTheEmptyDay() async throws {
        let store = try await seeded()
        let deleted = try store.deleteDay(day)
        XCTAssertNil(deleted.draft)
        store.updateDraft(Draft(day: day, items: items([(.word, "새 조각")]), kind: .word, raw: "", editingID: nil, changed: true), for: day)
        try store.restoreDay(deleted)
        XCTAssertEqual(store.draft(for: day)?.items.map(\.value), saved.map(\.value) + ["새 조각"])
    }

    func testUndoKeepsWhatWasSavedAfterTheDelete() async throws {
        let store = try await seeded()
        let deleted = try store.deleteDay(day)
        try store.save(day: day, items: items([(.word, "새 기록")]))
        try store.restoreDay(deleted)
        XCTAssertEqual(store.items(on: day).map(\.value), saved.map(\.value) + ["새 기록"])
        XCTAssertNil(store.draft(for: day))
        let relaunched = await self.store()
        XCTAssertEqual(relaunched.items(on: day).map(\.value), saved.map(\.value) + ["새 기록"])
    }

    // MARK: Editor header in a narrow pane

    /// v0.6: on the first row the capsule keeps 8 from back and from ⋯ / ✓ and is never narrower
    /// than its measured content; when that cannot be, it sits centred on a second row (the day
    /// pane of a 600–667 wide window, a 320 wide screen).
    func testEditorHeaderNeverOverlapsItsButtons() {
        let gap = ScreenChrome.editorActionGap
        let back = ScreenChrome.edgeInset + ScreenChrome.buttonSize + gap
        for width in stride(from: CGFloat(280), through: 700, by: 0.5) {
            for selectable in [true, false] {
                for (ideal, least) in [(CGFloat(150), CGFloat(150)), (150, 126), (195, 164), (240, 210)] {
                    let layout = ScreenChrome.editorHeader(width: width, hasSelectableItems: selectable,
                                                           capsuleWidth: ideal, capsuleMinWidth: least)
                    let limit = (layout.more ?? layout.check) - gap
                    let at = "\(width) \(selectable) \(ideal)/\(least)"
                    XCTAssertLessThanOrEqual(layout.dateCapsuleWidth, ideal, at)
                    if layout.dateCapsuleRow == 1 {
                        XCTAssertGreaterThanOrEqual(layout.dateCapsuleX, back, at)
                        XCTAssertLessThanOrEqual(layout.dateCapsuleX + layout.dateCapsuleWidth, limit, at)
                        XCTAssertGreaterThanOrEqual(layout.dateCapsuleWidth, least, at)
                    } else {
                        XCTAssertEqual(layout.dateCapsuleRow, 2, at)
                        XCTAssertEqual(layout.dateCapsuleCenterX, width / 2, accuracy: 0.001, at)
                        XCTAssertLessThan(limit - back, least, "\(at) left the first row with room to spare")
                        XCTAssertGreaterThanOrEqual(layout.dateCapsuleX, ScreenChrome.edgeInset, at)
                    }
                }
            }
        }
        // A 300 wide pane with ⋯: nothing fits between back and ⋯, so the capsule goes below.
        let narrow = ScreenChrome.editorHeader(width: 300, hasSelectableItems: true, capsuleMinWidth: 126)
        XCTAssertEqual(narrow.dateCapsuleRow, 2)
        XCTAssertEqual(narrow.dateCapsuleX, 75)
        XCTAssertEqual(narrow.dateCapsuleWidth, 150)
        // Narrowed to its measured content before it leaves the row.
        let narrowed = ScreenChrome.editorHeader(width: 334, hasSelectableItems: true, capsuleMinWidth: 126)
        XCTAssertEqual(narrowed.dateCapsuleRow, 1)
        XCTAssertEqual(narrowed.dateCapsuleX, 72)
        XCTAssertEqual(narrowed.dateCapsuleWidth, 134)
        XCTAssertTrue(narrowed.narrowed)
        // The shared 360 and 390 cases: 8 clear of ⋯.
        XCTAssertEqual(ScreenChrome.editorHeader(width: 360, hasSelectableItems: true).dateCapsuleX, 82)
        XCTAssertEqual(ScreenChrome.editorHeader(width: 390, hasSelectableItems: true).dateCapsuleX, 112)
    }

    // MARK: Editor deletes

    func testEditorDeleteSaveAndRelaunch() async throws {
        let store = try await seeded()
        let model = EditorModel(day: day, items: store.items(on: day), draft: nil)
        model.delete(ids: [saved[1].id])
        try store.save(day: day, items: try XCTUnwrap(model.itemsForSaving()))
        let relaunched = await self.store()
        XCTAssertEqual(relaunched.items(on: day).map(\.value), ["살구잼", "🍊"])
    }

    func testEditorMultiDeleteUndoRestoresPositions() async throws {
        let store = try await seeded()
        let model = EditorModel(day: day, items: store.items(on: day), draft: nil)
        model.beginSelection()
        model.toggleSelection(saved[0].id)
        model.toggleSelection(saved[2].id)
        model.deleteSelected()
        XCTAssertEqual(model.items.map(\.value), ["연남동"])
        XCTAssertNil(model.selection)
        model.undoDelete()
        XCTAssertEqual(model.items, saved)
    }

    func testClearingAnItemWhileEditingRemovesItOnSave() async throws {
        let store = try await seeded()
        let model = EditorModel(day: day, items: store.items(on: day), draft: nil)
        model.edit(saved[0])
        model.raw = "   "
        try store.save(day: day, items: try XCTUnwrap(model.itemsForSaving()))
        XCTAssertEqual(store.items(on: day).map(\.value), ["연남동", "🍊"])
    }

    func testDeletingTheItemBeingEditedKeepsNothingOfIt() async throws {
        let store = try await seeded()
        let model = EditorModel(day: day, items: store.items(on: day), draft: nil)
        model.edit(saved[1])
        model.raw = "망원동"
        model.delete(ids: [saved[1].id])
        XCTAssertNil(model.editingID)
        XCTAssertEqual(model.raw, "")
        XCTAssertEqual(model.itemsForSaving()?.map(\.value), ["살구잼", "🍊"], "the edited text does not come back as a piece")
    }

    func testDeletingEverythingInTheEditorDeletesTheDay() async throws {
        let store = try await seeded()
        let model = EditorModel(day: day, items: store.items(on: day), draft: nil)
        model.delete(ids: Set(saved.map(\.id)))
        try store.save(day: day, items: try XCTUnwrap(model.itemsForSaving()))
        XCTAssertFalse(store.sortedDays.contains(day))
        XCTAssertFalse(EditorModel.isCountedSave(previous: saved, saved: []), "a deletion is not a counted save")
    }

    // MARK: Date change keeps the target's text

    func testMovingWithoutTextKeepsTheTargetsTypedText() {
        let target = Draft(day: otherDay, items: [], kind: .place, raw: "한강", editingID: nil, changed: false)
        let current = Draft(day: day, items: items([(.word, "새")]), kind: .word, raw: "", editingID: nil, changed: true)
        let outcome = EntryDateChange.change(current: current, saved: [], to: otherDay, targetSaved: [],
                                             targetDraft: target, wholeDay: false)
        XCTAssertEqual(outcome.targetDraft?.raw, "한강", "the target's typed text is not replaced by nothing")
        XCTAssertEqual(outcome.targetDraft?.kind, .place)
        XCTAssertEqual(outcome.targetDraft?.items.map(\.value), ["새"])
    }

    func testMovingTextOntoTypedTextKeepsBoth() {
        let target = Draft(day: otherDay, items: [], kind: .place, raw: "한강", editingID: nil, changed: false)
        let current = Draft(day: day, items: [], kind: .word, raw: "산책", editingID: nil, changed: true)
        let outcome = EntryDateChange.change(current: current, saved: [], to: otherDay, targetSaved: [],
                                             targetDraft: target, wholeDay: false)
        XCTAssertEqual(outcome.targetDraft?.items.map(\.value), ["산책"], "the moving text becomes a piece")
        XCTAssertEqual(outcome.targetDraft?.raw, "한강")
    }

    /// Review of PR 11: text that is not a valid piece (16:2 as a time) replaced the text kept on
    /// the new day. It now stays behind as the draft of the day being left.
    func testMovingInvalidTextOntoTypedTextKeepsBoth() {
        let target = Draft(day: otherDay, items: items([(.word, "산책")]), kind: .place, raw: "한강", editingID: nil, changed: true)
        let current = Draft(day: day, items: items([(.word, "새")]), kind: .time, raw: "16:2", editingID: nil, changed: true)
        guard case .value = ItemValidator.normalize(.time, "16:2") else {
            let outcome = EntryDateChange.change(current: current, saved: [], to: otherDay, targetSaved: [],
                                                 targetDraft: target, wholeDay: false)
            XCTAssertEqual(outcome.targetDraft?.raw, "한강", "the target's typed text is not replaced")
            XCTAssertEqual(outcome.targetDraft?.kind, .place)
            XCTAssertEqual(outcome.targetDraft?.items.map(\.value), ["산책", "새"], "new pieces still travel")
            XCTAssertEqual(outcome.sourceDraft?.raw, "16:2", "the text that could not travel is kept where it was typed")
            XCTAssertEqual(outcome.sourceDraft?.kind, .time)
            XCTAssertEqual(outcome.sourceDraft?.items, [])
            return
        }
        XCTFail("16:2 is expected to be an invalid time")
    }

    func testEditorDateCapsuleGrowsWithLargerTextOnlyIntoFreeRoom() throws {
        let wide = ScreenChrome.editorHeader(width: 475.5, hasSelectableItems: true, capsuleWidth: 210)
        XCTAssertEqual(wide.dateCapsuleWidth, 210)
        XCTAssertEqual(wide.dateCapsuleCenterX, 237.75, accuracy: 0.001)
        let phone = ScreenChrome.editorHeader(width: 390, hasSelectableItems: true, capsuleWidth: 260, capsuleMinWidth: 180)
        // Grown, it keeps 8 from back and from ⋯, and takes only the room there is.
        XCTAssertEqual(phone.dateCapsuleRow, 1)
        XCTAssertEqual(phone.dateCapsuleX, 72)
        XCTAssertEqual(phone.dateCapsuleX + phone.dateCapsuleWidth, try XCTUnwrap(phone.more) - 8)
        // When its text needs more than that room, it goes under the buttons at the width it asked for.
        let tight = ScreenChrome.editorHeader(width: 390, hasSelectableItems: true, capsuleWidth: 260, capsuleMinWidth: 230)
        XCTAssertEqual(tight.dateCapsuleRow, 2)
        XCTAssertEqual(tight.dateCapsuleWidth, 260)
        XCTAssertEqual(tight.dateCapsuleCenterX, 195, accuracy: 0.001)
    }
}

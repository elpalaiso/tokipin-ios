import Foundation
import Observation

/// On-disk format, also used for JSON export (see README "Data format").
struct RecordArchive: Codable, Sendable {
    struct Day: Codable, Sendable {
        var date: DayKey
        var items: [RecordItem]
        var updatedAt: String
        /// 이야기 (UX v0.8 §7): written only when the day has one. Absent or null reads as none; any
        /// other non-string refuses the whole file (the decoder throws).
        var story: String?

        init(date: DayKey, items: [RecordItem], updatedAt: String, story: String? = nil) {
            self.date = date
            self.items = items
            self.updatedAt = updatedAt
            self.story = story
        }

        init(date: DayKey, items: [RecordItem], updatedAt: Date, story: String? = nil) {
            self.init(date: date, items: items, updatedAt: updatedAt.ISO8601Format(), story: story)
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            date = try values.decode(DayKey.self, forKey: .date)
            items = try values.decode([RecordItem].self, forKey: .items)
            updatedAt = try values.decode(String.self, forKey: .updatedAt)
            story = try values.decodeIfPresent(String.self, forKey: .story)
            guard RecordImport.instant(updatedAt) != nil else {
                throw DecodingError.dataCorruptedError(forKey: .updatedAt, in: values, debugDescription: "Invalid record timestamp")
            }
        }
    }

    var version: Int = 1
    var days: [Day]
}

/// A moment that matched, or the day's story (`item` nil, `story` the result line before it is cut).
struct SearchResult: Identifiable, Hashable {
    let day: DayKey
    let item: RecordItem?
    /// A story result's whole text and the query it matched; the row's line is cut from them when
    /// the row is drawn, not for every story found.
    var storySource: String? = nil
    var query = ""
    var locale = Locale(identifier: "en")

    /// The line a story result shows (`DayStory.snippet`); nil for a moment.
    var story: String? { storySource.map { DayStory.snippet($0, query: query, locale: locale) } }

    /// The day and the moment (nil for the day's story): no text is built to tell rows apart.
    struct ID: Hashable {
        let day: DayKey
        let item: UUID?
    }

    var id: ID { ID(day: day, item: item?.id) }
}

enum StoreError: Error {
    case notLoaded
    case sampleIsPrivate
}

/// Owns every saved record and the single in-progress draft.
/// Records live in Application Support as JSON; writes are atomic so a failed
/// write never replaces the previous file.
@MainActor
@Observable
final class RecordStore {
    enum LoadState: Equatable { case idle, loading, loaded, failed }

    private(set) var state: LoadState = .idle
    private(set) var records: [DayKey: [RecordItem]] = [:]
    private(set) var updatedAt: [DayKey: String] = [:]
    /// 이야기 per day (UX v0.8): only on days with moments, trimmed, line breaks "\n".
    private(set) var stories: [DayKey: String] = [:]
    /// Unsaved story text per day, kept apart from the moments' drafts.
    private(set) var storyDrafts: [DayKey: String] = [:]
    /// Derived from `records`, kept in step on every write so views never scan all days per
    /// frame: days per month (newest first), recorded months and years, earliest day.
    private(set) var monthIndex: [MonthKey: [DayKey]] = [:]
    private(set) var recordedMonths: Set<MonthKey> = []
    private(set) var recordedYears: Set<Int> = []
    private(set) var earliestDay: DayKey?
    /// Lower-cased search text per day, in the locale it was made for. Built in the background
    /// after loading (or on the first search); a write remakes only the days it changed.
    @ObservationIgnored private var searchEntries: [DayKey: [SearchEntry]]?
    @ObservationIgnored private var searchIndexLocale = ""
    /// Days written since `searchEntries` was made.
    @ObservationIgnored private var staleSearchDays: Set<DayKey> = []
    /// The last search and its answer: the list asks again on every redraw while the query is the
    /// same. Forgotten on any write.
    @ObservationIgnored private var lastSearch: (key: SearchKey, results: [SearchResult])?
    private struct SearchKey: Equatable {
        let query: String, locale: String, kind: ItemKind?, storyKind: Bool
    }
    /// Bumped on every full reindex so a background build never lands on other records.
    @ObservationIgnored private var indexGeneration = 0
    /// Encoded JSON per saved day (see `write`).
    @ObservationIgnored private var dayJSON: [DayKey: Data] = [:]
    /// Bumped on every write so a background cache fill never lands on newer data.
    @ObservationIgnored private var recordsVersion = 0
    /// Unsaved editor state, one per day, so a draft on one day never overwrites another's.
    private(set) var drafts: [DayKey: Draft] = [:]
    /// True until a saved record is loaded or the first real editor is available to use.
    private(set) var isFirstLaunch: Bool

    private struct Files {
        let directory: URL
        var recordsURL: URL { directory.appendingPathComponent("records.json") }
        var draftURL: URL { directory.appendingPathComponent("draft.json") }
        var draftsURL: URL { directory.appendingPathComponent("drafts.json") }
        var storyDraftsURL: URL { directory.appendingPathComponent("story-drafts.json") }
    }
    @ObservationIgnored private let files: Files?
    @ObservationIgnored private let defaults: UserDefaults?
    var isSample: Bool { files == nil }
    @ObservationIgnored private let firstLaunchKey = "tokipin.hasOpenedEditor"
    /// Tests use this to simulate a full disk.
    @ObservationIgnored var simulateWriteFailure = false

    init(directory: URL? = nil, defaults: UserDefaults = .standard) {
        self.files = Files(directory: directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tokipin", isDirectory: true))
        self.defaults = defaults
        self.isFirstLaunch = !defaults.bool(forKey: firstLaunchKey)
    }

    /// Trial edits use the same journal operations and indexes, without a disk location or preferences.
    init(sample: RecordArchive) {
        files = nil
        defaults = nil
        isFirstLaunch = false
        for day in sample.days where !day.items.isEmpty {
            records[day.date] = day.items
            updatedAt[day.date] = day.updatedAt
            if let story = day.story.map(DayStory.clean), !story.isEmpty { stories[day.date] = story }
        }
        reindex()
        state = .loaded
    }

    // MARK: Loading

    func load() async {
        guard let files else { return }
        state = .loading
        let recordsURL = files.recordsURL
        let draftURL = files.draftURL
        let draftsURL = files.draftsURL
        let storyDraftsURL = files.storyDraftsURL
        // Another store on the same folder may still be writing its drafts (tests, a reload).
        DraftFiles.shared.flush()
        let result: Result<(RecordArchive?, [Draft], [String: String]), Error> = await Task.detached(priority: .userInitiated) {
            do {
                var archive: RecordArchive?
                if FileManager.default.fileExists(atPath: recordsURL.path) {
                    let data = try Data(contentsOf: recordsURL)
                    archive = try JSONDecoder.tokipin.decode(RecordArchive.self, from: data)
                }
                // A broken draft must never block reading the records.
                var drafts = (try? Data(contentsOf: draftsURL)).flatMap { try? JSONDecoder.tokipin.decode([Draft].self, from: $0) } ?? []
                if drafts.isEmpty, let old = (try? Data(contentsOf: draftURL)).flatMap({ try? JSONDecoder.tokipin.decode(Draft.self, from: $0) }) {
                    drafts = [old]
                }
                // The single-draft file of early builds: read once above, replaced by drafts.json.
                if !drafts.isEmpty, FileManager.default.fileExists(atPath: draftURL.path) {
                    if (try? JSONEncoder.tokipin.encode(drafts).write(to: draftsURL, options: .atomic)) != nil {
                        try? FileManager.default.removeItem(at: draftURL)
                    }
                }
                let storyDrafts = (try? Data(contentsOf: storyDraftsURL)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
                return .success((archive, drafts, storyDrafts))
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let (archive, drafts, storyDrafts)):
            var records: [DayKey: [RecordItem]] = [:]
            var updated: [DayKey: String] = [:]
            var stories: [DayKey: String] = [:]
            for day in archive?.days ?? [] where !day.items.isEmpty {
                records[day.date] = day.items
                updated[day.date] = day.updatedAt
                // Kept as written (an imported story may be longer than the limit).
                if let story = day.story, !story.isEmpty { stories[day.date] = story }
            }
            self.records = records
            self.updatedAt = updated
            self.stories = stories
            // A story draft only belongs to a day with moments.
            self.storyDrafts = Dictionary(uniqueKeysWithValues: storyDrafts.compactMap { key, text in
                DayKey(string: key).flatMap { records[$0] != nil ? ($0, text) : nil }
            })
            reindex()
            primeDayJSON()
            prepareSearch()
            // A draft identical to what is saved holds nothing to resume.
            self.drafts = Dictionary(drafts.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
                .filter { day, draft in !(draft.raw.isEmpty && draft.items == (records[day] ?? [])) }
            if !records.isEmpty { markEditorOpened() }
            state = .loaded
        case .failure:
            state = .failed
        }
    }

    func markEditorOpened() {
        guard isFirstLaunch else { return }
        isFirstLaunch = false
        defaults?.set(true, forKey: firstLaunchKey)
    }

    func needsSampleCalendar(hasUsageChoice: Bool) -> Bool {
        state == .loaded && isFirstLaunch && records.isEmpty && drafts.isEmpty
            && !hasUsageChoice && defaults?.bool(forKey: "tokipin.completedSampleCalendar") == false
    }

    func completeSampleCalendar() {
        defaults?.set(true, forKey: "tokipin.completedSampleCalendar")
    }

    // MARK: Writing

    /// Saves the full item list for a day. An empty list removes the day, its story and its
    /// story draft (a story needs at least one moment; the editor asks first, UX v0.8 §5).
    func save(day: DayKey, items: [RecordItem]) throws {
        try save(day: day, items: items, story: items.isEmpty ? nil : stories[day])
    }

    /// Saves a day's moments and story together, in one write.
    private func save(day: DayKey, items: [RecordItem], story: String?) throws {
        guard state == .loaded else { throw StoreError.notLoaded }
        var next = records
        var nextUpdated = updatedAt
        var nextStories = stories
        if items.isEmpty {
            next[day] = nil
            nextUpdated[day] = nil
            nextStories[day] = nil
        } else {
            next[day] = items
            nextUpdated[day] = Date().ISO8601Format()
            nextStories[day] = story
        }
        try write(next, updated: nextUpdated, stories: nextStories, changed: [day])
        records = next
        updatedAt = nextUpdated
        stories = nextStories
        if items.isEmpty, storyDrafts[day] != nil { updateStoryDraft(nil, for: day) }
        reindex(month: day.monthKey)
        staleSearchDays.insert(day)
        lastSearch = nil
    }

    /// Saves or removes (nil) the day's story; the day's updatedAt changes. A day without moments
    /// takes no story.
    func saveStory(_ story: String?, for day: DayKey) throws {
        guard state == .loaded else { throw StoreError.notLoaded }
        let items = records[day] ?? []
        guard !items.isEmpty, stories[day] != story else { return }
        try save(day: day, items: items, story: story)
    }

    /// What a whole-day delete removed, kept for 실행 취소.
    struct DeletedDay: Equatable {
        let day: DayKey
        let items: [RecordItem]
        /// The day's draft as it was before the delete (nil: none).
        let draft: Draft?
        /// The draft left after the delete; undo only restores `draft` while this is unchanged.
        let draftAfter: Draft?
        /// The day's story and story draft, which go with its moments (UX v0.8 §5).
        var story: String? = nil
        var storyDraft: String? = nil
    }

    /// Deletes the day's saved items (Figma 04 "삭제 범위": saved items only; the draft being
    /// written is not deleted). A kept draft holds the saved items too (the pencil opens the whole
    /// day), so the deleted ones are taken out of it as well. Otherwise reopening the editor would
    /// bring them back and its ✓ would save them again. New pieces and typed text stay.
    @discardableResult
    func deleteDay(_ day: DayKey) throws -> DeletedDay {
        let items = records[day] ?? []
        let story = stories[day], storyDraft = storyDrafts[day]
        try save(day: day, items: [])
        let before = drafts[day]
        let after = before.flatMap { Self.draft($0, without: Set(items.map(\.id))) }
        if before != nil {
            drafts[day] = after
            writeDrafts()
        }
        return DeletedDay(day: day, items: items, draft: before, draftAfter: after, story: story, storyDraft: storyDraft)
    }

    /// Undo of `deleteDay`: the items, and the draft as it was if nothing has been written in it
    /// since (the editor writing the same draft again only changes `savedAt`).
    ///
    /// A draft written since is kept. It holds the whole day (✓ saves exactly its items), and it
    /// was written while the day had none, so the restored items go back in front of its own:
    /// without them the next ✓ would delete what 실행 취소 just brought back.
    func restoreDay(_ deleted: DeletedDay) throws {
        // Anything saved on the day since the delete stays, after the restored items.
        let restored = Set(deleted.items.map(\.id))
        // A story saved on the day since the delete stays; otherwise the deleted one comes back.
        try save(day: deleted.day, items: deleted.items + (records[deleted.day] ?? []).filter { !restored.contains($0.id) },
                 story: stories[deleted.day] ?? deleted.story)
        if storyDrafts[deleted.day] == nil, let storyDraft = deleted.storyDraft { updateStoryDraft(storyDraft, for: deleted.day) }
        let current = drafts[deleted.day]
        func content(_ draft: Draft?) -> Draft? {
            var draft = draft
            draft?.savedAt = nil
            return draft
        }
        if content(current) == content(deleted.draftAfter) {
            guard current != deleted.draft else { return }
            drafts[deleted.day] = deleted.draft
        } else if var newer = current {
            let held = Set(newer.items.map(\.id))
            let missing = deleted.items.filter { !held.contains($0.id) }
            guard !missing.isEmpty else { return }
            newer.items = missing + newer.items
            drafts[deleted.day] = newer
        } else {
            // The draft was cleared since (✓, or emptied): the saved day alone is the truth.
            return
        }
        writeDrafts()
    }

    /// `draft` without the items in `removed`; nil when nothing of it is left.
    static func draft(_ draft: Draft, without removed: Set<UUID>) -> Draft? {
        var draft = draft
        let kept = draft.items.filter { !removed.contains($0.id) }
        guard kept != draft.items else { return draft }
        draft.items = kept
        // An item being rewritten is gone: the typed text stays as a new piece.
        if let editing = draft.editingID, removed.contains(editing) { draft.editingID = nil }
        draft.changed = true
        return kept.isEmpty && draft.raw.isEmpty ? nil : draft
    }

    /// Fills the per-day JSON cache off the main thread after loading, so even the first save
    /// re-encodes only the day that changed.
    private func primeDayJSON() {
        let snapshot = records, updated = updatedAt, stories = stories, version = recordsVersion
        Task.detached(priority: .utility) {
            let encoder = JSONEncoder()
            var cache: [DayKey: Data] = [:]
            for (day, items) in snapshot {
                cache[day] = try? encoder.encode(RecordArchive.Day(date: day, items: items, updatedAt: updated[day] ?? Date().ISO8601Format(), story: stories[day]))
            }
            await MainActor.run { [cache] in
                if self.recordsVersion == version && self.dayJSON.isEmpty { self.dayJSON = cache }
            }
        }
    }

    // MARK: Index

    /// Full rebuild (load, import, replace).
    private func reindex() {
        var index: [MonthKey: [DayKey]] = [:]
        for day in records.keys { index[day.monthKey, default: []].append(day) }
        for key in index.keys { index[key]!.sort() }
        monthIndex = index
        recordedMonths = Set(index.keys)
        recordedYears = Set(index.keys.map(\.year))
        earliestDay = records.keys.min()
        searchEntries = nil
        staleSearchDays = []
        lastSearch = nil
        indexGeneration += 1
    }

    /// One month changed (a day saved or removed).
    private func reindex(month: MonthKey) {
        let days = records.keys.filter { $0.monthKey == month }.sorted()
        monthIndex[month] = days.isEmpty ? nil : days
        if days.isEmpty { recordedMonths.remove(month) } else { recordedMonths.insert(month) }
        recordedYears = Set(recordedMonths.map(\.year))
        earliestDay = monthIndex[recordedMonths.min() ?? month]?.first
    }

    /// Writes the whole archive atomically. Each day's JSON is cached, so saving one day
    /// re-encodes only that day (`changed`; nil = everything) and joins the rest.
    private func write(_ records: [DayKey: [RecordItem]], updated: [DayKey: String], stories: [DayKey: String], changed: Set<DayKey>?) throws {
        guard let files else { return }
        if simulateWriteFailure { throw CocoaError(.fileWriteOutOfSpace) }
        try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        var cache = changed == nil ? [:] : dayJSON
        let encoder = JSONEncoder()
        var data = Data(#"{"version":1,"days":["#.utf8)
        for (index, day) in records.keys.sorted().enumerated() {
            let chunk: Data
            if let cached = cache[day], changed?.contains(day) == false {
                chunk = cached
            } else {
                chunk = try encoder.encode(RecordArchive.Day(date: day, items: records[day]!, updatedAt: updated[day] ?? Date().ISO8601Format(), story: stories[day]))
                cache[day] = chunk
            }
            if index > 0 { data.append(UInt8(ascii: ",")) }
            data.append(chunk)
        }
        data.append(contentsOf: Array("]}".utf8))
        try data.write(to: files.recordsURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        // Only after a successful write; removed days drop out of the cache.
        dayJSON = cache.filter { records[$0.key] != nil }
        recordsVersion += 1
    }

    private static func archive(_ records: [DayKey: [RecordItem]], updated: [DayKey: String], stories: [DayKey: String]) -> RecordArchive {
        RecordArchive(days: records.keys.sorted().map {
            .init(date: $0, items: records[$0]!, updatedAt: updated[$0] ?? Date().ISO8601Format(), story: stories[$0])
        })
    }

    /// Replaces every record (debug sample data, tests). Saved atomically like any write.
    func replaceAll(with archive: RecordArchive) throws {
        guard state == .loaded else { throw StoreError.notLoaded }
        var next: [DayKey: [RecordItem]] = [:]
        var nextUpdated: [DayKey: String] = [:]
        var nextStories: [DayKey: String] = [:]
        for day in archive.days where !day.items.isEmpty {
            next[day.date] = day.items
            nextUpdated[day.date] = day.updatedAt
            if let story = day.story.map(DayStory.clean), !story.isEmpty { nextStories[day.date] = story }
        }
        try write(next, updated: nextUpdated, stories: nextStories, changed: nil)
        records = next
        updatedAt = nextUpdated
        stories = nextStories
        reindex()
        prepareSearch()
        drafts = [:]
        writeDrafts()
        storyDrafts = [:]
        writeStoryDrafts()
    }

    // MARK: Draft

    func draft(for day: DayKey) -> Draft? { drafts[day] }

    /// The most recently touched draft (resumed after the app was interrupted).
    var latestDraft: Draft? {
        drafts.values.max { ($0.savedAt ?? .distantPast) < ($1.savedAt ?? .distantPast) }
    }

    /// Stores or clears the draft of one day; other days' drafts are untouched.
    func updateDraft(_ draft: Draft?, for day: DayKey) {
        if var draft {
            draft.savedAt = Date()
            drafts[day] = draft
        } else {
            drafts[day] = nil
        }
        writeDrafts()
    }

    /// Drafts change on every keystroke, so their file is written off the main thread (only the
    /// newest state, see `DraftFiles`). Drafts stay in memory; losing the on-disk copy is not fatal.
    private func writeDrafts() {
        guard let files else { return }
        let list = drafts.keys.sorted().map { drafts[$0]! }
        DraftFiles.shared.write(to: files.draftsURL, in: files.directory) {
            list.isEmpty ? nil : try? JSONEncoder.tokipin.encode(list)
        }
    }

    // MARK: Story draft

    func storyDraft(for day: DayKey) -> String? { storyDrafts[day] }

    /// Stores (an empty text too: a cleared story not yet confirmed) or clears a day's story draft.
    func updateStoryDraft(_ text: String?, for day: DayKey) {
        guard storyDrafts[day] != text else { return }
        storyDrafts[day] = text
        writeStoryDrafts()
    }

    private func writeStoryDrafts() {
        guard let files else { return }
        let byKey = Dictionary(uniqueKeysWithValues: storyDrafts.map { ($0.key.string, $0.value) })
        DraftFiles.shared.write(to: files.storyDraftsURL, in: files.directory) {
            byKey.isEmpty ? nil : try? JSONEncoder.tokipin.encode(byKey)
        }
    }

    /// Waits for draft files still being written (before the app is suspended).
    func finishDraftWrites() { DraftFiles.shared.flush() }

    // MARK: Queries

    var isEmpty: Bool { records.isEmpty }

    /// Newest first (search results keep this order).
    var sortedDays: [DayKey] { monthIndex.keys.sorted(by: >).flatMap { monthIndex[$0]!.reversed() } }

    func items(on day: DayKey) -> [RecordItem] { records[day] ?? [] }

    func story(on day: DayKey) -> String? { stories[day] }

    /// Oldest first, from the month index: 기록한 날 reads a month from the 1st down (UX v0.7 §2).
    func days(in month: MonthKey) -> [DayKey] { monthIndex[month] ?? [] }

    /// The month's most recent recorded day: the day a month stands for when the selection is
    /// elsewhere (pinch, wheel, year view, tour). Unchanged by the card order.
    func latestDay(in month: MonthKey) -> DayKey? { monthIndex[month]?.last }

    /// Matches item text, a kind name ("장소"), or a date ("11.25", "2026.11").
    /// Stories match like moments, after the day's moments (UX v0.8 §6); `storyLabel` is the story's
    /// kind name ("이야기"), which lists every story.
    func search(_ query: String, locale: Locale = TimeRules.displayLocale,
                kindLabel: (ItemKind) -> String = { $0.label },
                storyLabel: String = String(localized: "story.name", defaultValue: "이야기")) -> [SearchResult] {
        // One case rule for the query and everything indexed: the app locale's (Turkish İ/ı included).
        let q = Self.searchForm(query.trimmingCharacters(in: .whitespaces), locale: locale)
        guard !q.isEmpty else { return [] }
        // Kind names match whatever their case on screen ("Place", "place", "Ort").
        let kind = ItemKind.allCases.first {
            kindLabel($0).compare(q, options: .caseInsensitive, range: nil, locale: locale) == .orderedSame
        }
        let storyKind = storyLabel.compare(q, options: .caseInsensitive, range: nil, locale: locale) == .orderedSame
        let key = SearchKey(query: query, locale: locale.identifier, kind: kind, storyKind: storyKind)
        if let lastSearch, lastSearch.key == key { return lastSearch.results }
        let entries = searchIndex(locale: locale)
        // Bridged once: a Swift string handed to `range(of:)` is bridged again for every entry.
        let needle = q as NSString
        var results: [SearchResult] = []
        // Dates only match queries made of digits and separators ("11.25", "2026.11").
        let datelike = q.count >= 2 && q.allSatisfy { $0.isNumber || $0 == "." || $0 == "-" }
        let labelLike = q.count >= 3
        for day in sortedDays { for entry in entries[day] ?? [] {
            let dateMatch = (datelike && entry.date.range(of: needle as String, options: .literal).location != NSNotFound)
                || (labelLike && entry.label.range(of: needle as String, options: .literal).location != NSNotFound)
            let kindMatch = entry.item.map { $0.kind == kind } ?? storyKind
            if dateMatch || kindMatch || entry.text.range(of: needle as String, options: .literal).location != NSNotFound {
                results.append(SearchResult(day: entry.day, item: entry.item, storySource: entry.story, query: query, locale: locale))
            }
        } }
        lastSearch = (key, results)
        return results
    }

    /// One indexed moment or story.
    struct SearchEntry: @unchecked Sendable {
        let day: DayKey
        let item: RecordItem?
        let story: String?
        let text: NSString
        let date: NSString
        let label: NSString
    }

    /// The index for `locale`, made whole when missing and brought up to date for written days.
    private func searchIndex(locale: Locale) -> [DayKey: [SearchEntry]] {
        if searchEntries == nil || searchIndexLocale != locale.identifier {
            searchEntries = Self.searchEntries(records: records, stories: stories, locale: locale)
            searchIndexLocale = locale.identifier
            staleSearchDays = []
        } else if !staleSearchDays.isEmpty {
            let fresh = Self.searchEntries(records: records.filter { staleSearchDays.contains($0.key) }, stories: stories, locale: locale)
            for day in staleSearchDays { searchEntries![day] = fresh[day] }
            staleSearchDays = []
        }
        return searchEntries!
    }

    /// Makes the search index off the main thread, so the first search after launch does not wait
    /// for it (about 0.08 s for ten years of records on a Mac, more on a phone).
    func prepareSearch(locale: Locale = TimeRules.displayLocale) {
        guard searchEntries == nil else { return }
        let records = records, stories = stories, generation = indexGeneration
        Task.detached(priority: .utility) {
            let entries = Self.searchEntries(records: records, stories: stories, locale: locale)
            await MainActor.run {
                guard self.indexGeneration == generation, self.searchEntries == nil else { return }
                self.searchEntries = entries
                self.searchIndexLocale = locale.identifier
            }
        }
    }

    nonisolated private static func searchEntries(records: [DayKey: [RecordItem]], stories: [DayKey: String], locale: Locale) -> [DayKey: [SearchEntry]] {
        let labeler = DayKey.labeler(locale: locale)
        let spoken = DayKey.formatter(template: "yMMMMdEEEE", locale: locale)
        var index: [DayKey: [SearchEntry]] = [:]
        index.reserveCapacity(records.count)
        for (day, items) in records {
            let date = (day.dotted + " " + day.string) as NSString
            // The date as the app shows and reads it ("Wed, 25 Nov 2026", "Wednesday 25 November 2026").
            let label = searchForm(labeler(day) + "\n" + spoken.string(from: day.date), locale: locale) as NSString
            var entries = items.map { item in
                // Times match as stored ("18:45") and as shown ("6:45 PM").
                let text = item.kind == .time ? item.value + "\n" + item.displayValue : item.value
                return SearchEntry(day: day, item: item, story: nil, text: searchForm(text, locale: locale) as NSString, date: date, label: label)
            }
            if let story = stories[day] {
                entries.append(SearchEntry(day: day, item: nil, story: story, text: searchForm(story, locale: locale) as NSString, date: date, label: label))
            }
            index[day] = entries
        }
        return index
    }

    /// Lower-cased in the app locale, with formatter spaces (narrow/no-break, thin) turned into
    /// plain spaces so a typed "6:45 PM" matches the formatted "6:45\u{202F}PM".
    nonisolated static func searchForm(_ text: String, locale: Locale) -> String {
        let lowered = text.lowercased(with: locale)
        // Most strings hold none of these spaces: one scan, no copy.
        guard lowered.unicodeScalars.contains(where: isSpecialSpace) else { return lowered }
        var plain = String.UnicodeScalarView()
        plain.append(contentsOf: lowered.unicodeScalars.lazy.map { isSpecialSpace($0) ? " " : $0 })
        return String(plain)
    }

    /// Narrow no-break, no-break, thin and figure spaces that formatters put in dates and times.
    nonisolated private static func isSpecialSpace(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x202F, 0x00A0, 0x2009, 0x2007: true
        default: false
        }
    }

    /// Recalculate against current records and drafts on confirmation. The MainActor contains
    /// the merge and its single atomic write, so another editor cannot interleave a save.
    func importRecords(_ backup: RecordImport, commit: Bool) throws -> RecordImportSummary {
        guard state == .loaded else { throw StoreError.notLoaded }
        guard !isSample else { throw StoreError.sampleIsPrivate }
        let existingIDs = Set(records.values.lazy.flatMap { $0 }.map(\.id))
        var next = records
        var stamps = updatedAt
        var changed = Set<DayKey>()
        var summary = RecordImportSummary()
        var nextStories = stories
        for day in backup.days {
            let additions = day.items.filter { !existingIDs.contains($0.id) }
            summary.existing += day.items.count - additions.count
            var gained = 0
            if drafts[day.date] != nil {
                summary.draft += additions.count
            } else {
                gained = additions.count
            }
            // UX v0.8 §7: the device's story and story draft win; a story needs a moment.
            let story = day.story.map(DayStory.clean) ?? ""
            var storyIn = false
            if !story.isEmpty, stories[day.date] == nil, storyDrafts[day.date] == nil,
               (records[day.date]?.count ?? 0) + gained > 0 {
                summary.stories += 1
                storyIn = true
            }
            guard gained > 0 || storyIn else { continue }
            summary.added += gained
            guard commit else { continue }
            if gained > 0 { next[day.date, default: []].append(contentsOf: additions) }
            if storyIn { nextStories[day.date] = story }
            if let local = stamps[day.date], let localTime = RecordImport.instant(local),
               let importedTime = RecordImport.instant(day.updatedAt) {
                stamps[day.date] = localTime >= importedTime ? local : day.updatedAt
            } else {
                stamps[day.date] = day.updatedAt
            }
            changed.insert(day.date)
        }
        if !changed.isEmpty {
            try write(next, updated: stamps, stories: nextStories, changed: changed)
            records = next
            updatedAt = stamps
            stories = nextStories
            reindex()
            prepareSearch()
        }
        return summary
    }

    func exportData() throws -> Data {
        guard !isSample else { throw StoreError.sampleIsPrivate }
        return try JSONEncoder.tokipin.encode(Self.archive(records, updated: updatedAt, stories: stories))
    }
}

extension JSONEncoder {
    static var tokipin: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    static var tokipin: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Writes draft files in order on one background queue. A file asked for again before its write
/// starts is written once, with the newest content (typing produces one request per keystroke).
final class DraftFiles: @unchecked Sendable {
    static let shared = DraftFiles()

    private let queue = DispatchQueue(label: "com.tokipin.app.drafts", qos: .utility)
    private let lock = NSLock()
    /// The newest content per file not yet written; the closure returns nil to remove the file.
    private var pending: [URL: @Sendable () -> Data?] = [:]

    func write(to url: URL, in directory: URL, _ content: @escaping @Sendable () -> Data?) {
        lock.lock()
        let queued = pending[url] != nil
        pending[url] = content
        lock.unlock()
        guard !queued else { return }
        queue.async { [self] in
            lock.lock()
            let next = pending.removeValue(forKey: url)
            lock.unlock()
            guard let next else { return }
            if let data = next() {
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try? data.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// Returns once every write asked for so far is on disk.
    func flush() { queue.sync {} }
}

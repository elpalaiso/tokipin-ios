import Foundation
import Observation

/// On-disk format, also used for JSON export (see README "Data format").
struct RecordArchive: Codable, Sendable {
    struct Day: Codable, Sendable {
        var date: DayKey
        var items: [RecordItem]
        var updatedAt: String

        init(date: DayKey, items: [RecordItem], updatedAt: String) {
            self.date = date
            self.items = items
            self.updatedAt = updatedAt
        }

        init(date: DayKey, items: [RecordItem], updatedAt: Date) {
            self.init(date: date, items: items, updatedAt: updatedAt.ISO8601Format())
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            date = try values.decode(DayKey.self, forKey: .date)
            items = try values.decode([RecordItem].self, forKey: .items)
            updatedAt = try values.decode(String.self, forKey: .updatedAt)
            guard RecordImport.instant(updatedAt) != nil else {
                throw DecodingError.dataCorruptedError(forKey: .updatedAt, in: values, debugDescription: "Invalid record timestamp")
            }
        }
    }

    var version: Int = 1
    var days: [Day]
}

struct SearchResult: Identifiable, Hashable {
    let day: DayKey
    let item: RecordItem
    var id: String { day.string + item.id.uuidString }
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
    /// Derived from `records`, kept in step on every write so views never scan all days per
    /// frame: days per month (newest first), recorded months and years, earliest day.
    private(set) var monthIndex: [MonthKey: [DayKey]] = [:]
    private(set) var recordedMonths: Set<MonthKey> = []
    private(set) var recordedYears: Set<Int> = []
    private(set) var earliestDay: DayKey?
    /// Lower-cased search text, built on the first search after a change.
    @ObservationIgnored private var searchIndex: [(day: DayKey, item: RecordItem, text: NSString, date: NSString, label: NSString)]?
    @ObservationIgnored private var searchIndexLocale = ""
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
        let result: Result<(RecordArchive?, [Draft]), Error> = await Task.detached(priority: .userInitiated) {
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
                return .success((archive, drafts))
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let (archive, drafts)):
            var records: [DayKey: [RecordItem]] = [:]
            var updated: [DayKey: String] = [:]
            for day in archive?.days ?? [] where !day.items.isEmpty {
                records[day.date] = day.items
                updated[day.date] = day.updatedAt
            }
            self.records = records
            self.updatedAt = updated
            reindex()
            primeDayJSON()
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

    /// Saves the full item list for a day. An empty list removes the day.
    func save(day: DayKey, items: [RecordItem]) throws {
        guard state == .loaded else { throw StoreError.notLoaded }
        var next = records
        var nextUpdated = updatedAt
        if items.isEmpty {
            next[day] = nil
            nextUpdated[day] = nil
        } else {
            next[day] = items
            nextUpdated[day] = Date().ISO8601Format()
        }
        try write(next, updated: nextUpdated, changed: [day])
        records = next
        updatedAt = nextUpdated
        reindex(month: day.monthKey)
    }

    /// What a whole-day delete removed, kept for 실행 취소.
    struct DeletedDay: Equatable {
        let day: DayKey
        let items: [RecordItem]
        /// The day's draft as it was before the delete (nil: none).
        let draft: Draft?
        /// The draft left after the delete; undo only restores `draft` while this is unchanged.
        let draftAfter: Draft?
    }

    /// Deletes the day's saved items (Figma 04 "삭제 범위": saved items only; the draft being
    /// written is not deleted). A kept draft holds the saved items too (the pencil opens the whole
    /// day), so the deleted ones are taken out of it as well. Otherwise reopening the editor would
    /// bring them back and its ✓ would save them again. New pieces and typed text stay.
    @discardableResult
    func deleteDay(_ day: DayKey) throws -> DeletedDay {
        let items = records[day] ?? []
        try save(day: day, items: [])
        let before = drafts[day]
        let after = before.flatMap { Self.draft($0, without: Set(items.map(\.id))) }
        if before != nil {
            drafts[day] = after
            writeDrafts()
        }
        return DeletedDay(day: day, items: items, draft: before, draftAfter: after)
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
        try save(day: deleted.day, items: deleted.items + (records[deleted.day] ?? []).filter { !restored.contains($0.id) })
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
        let snapshot = records, updated = updatedAt, version = recordsVersion
        Task.detached(priority: .utility) {
            let encoder = JSONEncoder()
            var cache: [DayKey: Data] = [:]
            for (day, items) in snapshot {
                cache[day] = try? encoder.encode(RecordArchive.Day(date: day, items: items, updatedAt: updated[day] ?? Date().ISO8601Format()))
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
        searchIndex = nil
    }

    /// One month changed (a day saved or removed).
    private func reindex(month: MonthKey) {
        let days = records.keys.filter { $0.monthKey == month }.sorted()
        monthIndex[month] = days.isEmpty ? nil : days
        if days.isEmpty { recordedMonths.remove(month) } else { recordedMonths.insert(month) }
        recordedYears = Set(recordedMonths.map(\.year))
        earliestDay = monthIndex[recordedMonths.min() ?? month]?.first
        searchIndex = nil
    }

    /// Writes the whole archive atomically. Each day's JSON is cached, so saving one day
    /// re-encodes only that day (`changed`; nil = everything) and joins the rest.
    private func write(_ records: [DayKey: [RecordItem]], updated: [DayKey: String], changed: Set<DayKey>?) throws {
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
                chunk = try encoder.encode(RecordArchive.Day(date: day, items: records[day]!, updatedAt: updated[day] ?? Date().ISO8601Format()))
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

    private static func archive(_ records: [DayKey: [RecordItem]], updated: [DayKey: String]) -> RecordArchive {
        RecordArchive(days: records.keys.sorted().map {
            .init(date: $0, items: records[$0]!, updatedAt: updated[$0] ?? Date().ISO8601Format())
        })
    }

    /// Replaces every record (debug sample data, tests). Saved atomically like any write.
    func replaceAll(with archive: RecordArchive) throws {
        guard state == .loaded else { throw StoreError.notLoaded }
        var next: [DayKey: [RecordItem]] = [:]
        var nextUpdated: [DayKey: String] = [:]
        for day in archive.days where !day.items.isEmpty {
            next[day.date] = day.items
            nextUpdated[day.date] = day.updatedAt
        }
        try write(next, updated: nextUpdated, changed: nil)
        records = next
        updatedAt = nextUpdated
        reindex()
        drafts = [:]
        writeDrafts()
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

    private func writeDrafts() {
        guard let files else { return }
        do {
            try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
            if drafts.isEmpty {
                try? FileManager.default.removeItem(at: files.draftsURL)
            } else {
                let list = drafts.keys.sorted().map { drafts[$0]! }
                try JSONEncoder.tokipin.encode(list).write(to: files.draftsURL, options: .atomic)
            }
            try? FileManager.default.removeItem(at: files.draftURL)
        } catch {
            // Drafts stay in memory; losing the on-disk copy is not fatal.
        }
    }

    // MARK: Queries

    var isEmpty: Bool { records.isEmpty }

    /// Newest first (search results keep this order).
    var sortedDays: [DayKey] { monthIndex.keys.sorted(by: >).flatMap { monthIndex[$0]!.reversed() } }

    func items(on day: DayKey) -> [RecordItem] { records[day] ?? [] }

    /// Oldest first, from the month index: 기록한 날 reads a month from the 1st down (UX v0.7 §2).
    func days(in month: MonthKey) -> [DayKey] { monthIndex[month] ?? [] }

    /// The month's most recent recorded day: the day a month stands for when the selection is
    /// elsewhere (pinch, wheel, year view, tour). Unchanged by the card order.
    func latestDay(in month: MonthKey) -> DayKey? { monthIndex[month]?.last }

    /// Matches item text, a kind name ("장소"), or a date ("11.25", "2026.11").
    func search(_ query: String, locale: Locale = TimeRules.displayLocale,
                kindLabel: (ItemKind) -> String = { $0.label }) -> [SearchResult] {
        // One case rule for the query and everything indexed: the app locale's (Turkish İ/ı included).
        let q = Self.searchForm(query.trimmingCharacters(in: .whitespaces), locale: locale)
        guard !q.isEmpty else { return [] }
        // Kind names match whatever their case on screen ("Place", "place", "Ort").
        let kind = ItemKind.allCases.first {
            kindLabel($0).compare(q, options: .caseInsensitive, range: nil, locale: locale) == .orderedSame
        }
        if searchIndex == nil || searchIndexLocale != locale.identifier {
            searchIndexLocale = locale.identifier
            let labeler = DayKey.labeler(locale: locale)
            let spoken = DayKey.formatter(template: "yMMMMdEEEE", locale: locale)
            searchIndex = sortedDays.flatMap { day in
                let date = (day.dotted + " " + day.string) as NSString
                // The date as the app shows and reads it ("Wed, 25 Nov 2026", "Wednesday 25 November 2026").
                let label = Self.searchForm(labeler(day) + "\n" + spoken.string(from: day.date), locale: locale) as NSString
                return (records[day] ?? []).map { item in
                    // Times match as stored ("18:45") and as shown ("6:45 PM").
                    let text = item.kind == .time ? item.value + "\n" + item.displayValue : item.value
                    return (day, item, Self.searchForm(text, locale: locale) as NSString, date, label)
                }
            }
        }
        var results: [SearchResult] = []
        // Dates only match queries made of digits and separators ("11.25", "2026.11").
        let datelike = q.count >= 2 && q.allSatisfy { $0.isNumber || $0 == "." || $0 == "-" }
        let labelLike = q.count >= 3
        for entry in searchIndex! {
            let dateMatch = (datelike && entry.date.range(of: q, options: .literal).location != NSNotFound)
                || (labelLike && entry.label.range(of: q, options: .literal).location != NSNotFound)
            if dateMatch || entry.item.kind == kind || entry.text.range(of: q, options: .literal).location != NSNotFound {
                results.append(SearchResult(day: entry.day, item: entry.item))
            }
        }
        return results
    }

    /// Lower-cased in the app locale, with formatter spaces (narrow/no-break, thin) turned into
    /// plain spaces so a typed "6:45 PM" matches the formatted "6:45\u{202F}PM".
    static func searchForm(_ text: String, locale: Locale) -> String {
        let lowered = text.lowercased(with: locale)
        // Most strings hold none of these spaces: one scan, no copy.
        guard lowered.unicodeScalars.contains(where: isSpecialSpace) else { return lowered }
        var plain = String.UnicodeScalarView()
        plain.append(contentsOf: lowered.unicodeScalars.lazy.map { isSpecialSpace($0) ? " " : $0 })
        return String(plain)
    }

    /// Narrow no-break, no-break, thin and figure spaces that formatters put in dates and times.
    private static func isSpecialSpace(_ scalar: Unicode.Scalar) -> Bool {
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
        for day in backup.days {
            let additions = day.items.filter { !existingIDs.contains($0.id) }
            summary.existing += day.items.count - additions.count
            if drafts[day.date] != nil {
                summary.draft += additions.count
                continue
            }
            guard !additions.isEmpty else { continue }
            summary.added += additions.count
            guard commit else { continue }
            next[day.date, default: []].append(contentsOf: additions)
            if let local = stamps[day.date], let localTime = RecordImport.instant(local),
               let importedTime = RecordImport.instant(day.updatedAt) {
                stamps[day.date] = localTime >= importedTime ? local : day.updatedAt
            } else {
                stamps[day.date] = day.updatedAt
            }
            changed.insert(day.date)
        }
        if !changed.isEmpty {
            try write(next, updated: stamps, changed: changed)
            records = next
            updatedAt = stamps
            reindex()
        }
        return summary
    }

    func exportData() throws -> Data {
        guard !isSample else { throw StoreError.sampleIsPrivate }
        return try JSONEncoder.tokipin.encode(Self.archive(records, updated: updatedAt))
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

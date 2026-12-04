import Foundation

/// 이야기 (UX v0.8): one optional long text per day, below the day's moments. The rules here are
/// those of `native-spec/v0.8/day-story.cjs` and are tested against its cases.
///
/// Length counts what a person sees as one character (Swift `Character`, a grapheme cluster); a
/// line break is one. Text that comes in has its "\r\n" and "\r" turned into "\n".
enum DayStory {
    static let maxLength = 1000
    static let counterFrom = 900
    /// Characters kept before the first match on a search result line.
    static let snippetLead = 10

    // Figma 694:6888 (UX v0.8 §2).
    static let textSize: CGFloat = 16
    static let lineHeight: CGFloat = 27
    static let storyOpacity: Double = 0.86
    static let promptOpacity: Double = 0.62
    static let gapAfterLastMoment: CGFloat = 20
    /// `AppModel.searchHighlight` for a story result: 일간 shows one day, so one id serves every story.
    static let searchHighlightID = UUID(uuidString: "00000000-0000-0000-0000-00000000570e")!

    static func normalizeLineBreaks(_ text: String) -> String {
        guard text.unicodeScalars.contains("\r") else { return text }
        // "\r\n" is one Character in Swift; map scalars so both forms become "\n".
        var scalars = String.UnicodeScalarView()
        var previousCR = false
        for scalar in text.unicodeScalars {
            if scalar == "\r" {
                scalars.append("\n")
                previousCR = true
            } else {
                if !(scalar == "\n" && previousCR) { scalars.append(scalar) }
                previousCR = false
            }
        }
        return String(scalars)
    }

    /// The stored form of any story text that comes in; "" means no story.
    static func clean(_ text: String) -> String {
        normalizeLineBreaks(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func length(_ text: String) -> Int { normalizeLineBreaks(text).count }

    // MARK: 일간

    enum Row: String { case none, prompt, story }
    enum Opens: String { case empty, draft, story }

    static func entry(itemCount: Int, story: String?, draft: String?) -> (row: Row, opens: Opens?) {
        guard itemCount > 0 else { return (.none, nil) }
        let opens: Opens = draft != nil ? .draft : story != nil ? .story : .empty
        return (story != nil ? .story : .prompt, opens)
    }

    // MARK: Writing

    struct Counter: Equatable {
        var count: Int
        var visible: Bool
        var atLimit: Bool
        var over: Bool
    }

    static func counter(_ text: String) -> Counter {
        let count = length(text)
        return Counter(count: count, visible: count >= counterFrom, atLimit: count >= maxLength, over: count > maxLength)
    }

    /// `insert` added at the end of `text`, cut so the whole stays within the limit.
    static func input(_ text: String, insert: String) -> (text: String, truncated: Bool) {
        let replaced = replace(text, range: text.endIndex..<text.endIndex, with: insert)
        return (replaced.text, replaced.truncated)
    }

    /// The text field's edit: `range` of `text` replaced with `insert`, of which only what fits
    /// goes in (whole characters). Deleting is always allowed, even above the limit.
    static func replace(_ text: String, range: Range<String.Index>, with insert: String) -> (text: String, truncated: Bool) {
        let before = normalizeLineBreaks(String(text[..<range.lowerBound]))
        let after = normalizeLineBreaks(String(text[range.upperBound...]))
        let incoming = normalizeLineBreaks(insert)
        let room = max(0, maxLength - before.count - after.count)
        let kept = String(incoming.prefix(room))
        return (before + kept + after, kept.count < incoming.count)
    }

    /// A text view's change from `old` to `new`, held to the limit: the changed span is found
    /// from the common start and end, and only as much of the new span as fits goes in.
    static func applyEdit(old: String, new: String) -> (text: String, truncated: Bool) {
        let normalized = normalizeLineBreaks(new)
        guard normalized.count > maxLength, normalized.count > old.count else { return (normalized, false) }
        let oldChars = Array(old), newChars = Array(normalized)
        var start = 0
        while start < oldChars.count, start < newChars.count, oldChars[start] == newChars[start] { start += 1 }
        var end = 0
        while end < oldChars.count - start, end < newChars.count - start,
              oldChars[oldChars.count - 1 - end] == newChars[newChars.count - 1 - end] { end += 1 }
        let lower = old.index(old.startIndex, offsetBy: start)
        let upper = old.index(old.endIndex, offsetBy: -end)
        let inserted = String(newChars[start..<(newChars.count - end)])
        return replace(old, range: lower..<upper, with: inserted)
    }

    enum CommitAction: String { case save, delete, unchanged, blocked }

    struct Commit: Equatable {
        var action: CommitAction
        var story: String?
        var clearDraft: Bool
        var touchUpdatedAt: Bool
    }

    /// ✓ on the writing screen (`saved`: the day's saved story).
    static func commit(_ text: String, saved: String?) -> Commit {
        let next = clean(text)
        if next == (saved ?? "") { return Commit(action: .unchanged, story: saved, clearDraft: true, touchUpdatedAt: false) }
        if next.count > maxLength { return Commit(action: .blocked, story: saved, clearDraft: false, touchUpdatedAt: false) }
        if next.isEmpty { return Commit(action: .delete, story: nil, clearDraft: true, touchUpdatedAt: true) }
        return Commit(action: .save, story: next, clearDraft: true, touchUpdatedAt: true)
    }

    /// ‹ or a swipe back: the text stays as the day's draft unless it is the saved story.
    static func back(_ text: String, saved: String?) -> String? {
        let draft = normalizeLineBreaks(text)
        return draft == (saved ?? "") ? nil : draft
    }

    // MARK: Deleting

    enum DeleteLabel: String { case day, dayAndStory, momentsAndStory }

    /// Whether the editor's ✓ that leaves the day without moments asks first.
    static func lastMomentAsks(story: String?, draft: String?) -> Bool { story != nil || draft != nil }

    static func deleteDayLabel(story: String?) -> DeleteLabel { story != nil ? .dayAndStory : .day }

    // MARK: Search

    /// The text a story result shows before the row ends it with … at its width.
    static func snippet(_ story: String, query: String, locale: Locale = TimeRules.displayLocale) -> String {
        let flat = story.split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, let match = flat.range(of: q, options: .caseInsensitive, locale: locale) else { return flat }
        let start = flat.distance(from: flat.startIndex, to: match.lowerBound)
        guard start > snippetLead else { return flat }
        var rest = flat[flat.index(match.lowerBound, offsetBy: -snippetLead)...]
        if rest.first == " " { rest = rest.dropFirst() }
        return "…" + rest
    }
}

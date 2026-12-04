import Foundation

/// Only a fully checked v1 backup can reach the preview and merge operations.
struct RecordImport: Sendable {
    let days: [RecordArchive.Day]

    enum Invalid: Error { case archive }

    init(data: Data) throws {
        let archive = try JSONDecoder().decode(RecordArchive.self, from: data)
        guard archive.version == 1 else { throw Invalid.archive }
        var dates = Set<DayKey>()
        var ids = Set<UUID>()
        for day in archive.days {
            guard dates.insert(day.date).inserted else { throw Invalid.archive }
            for item in day.items {
                guard ids.insert(item.id).inserted,
                      !item.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      item.kind != .time || item.value.wholeMatch(of: #/(?:[01][0-9]|2[0-3]):[0-5][0-9]/#) != nil else {
                    throw Invalid.archive
                }
            }
        }
        days = archive.days
    }

    // Keep the original string on disk. Compare at nanosecond precision, even on systems where
    // Foundation's Date and ISO 8601 formatter only retain part of the fractional second.
    static func instant(_ stamp: String) -> (Date, Int)? {
        guard let parts = stamp.wholeMatch(of: #/([0-9]{4}-[0-9]{2}-[0-9]{2})T((?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9])(?:\.([0-9]{1,9}))?(Z|[+-](?:(?:0[0-9]|1[0-7]):[0-5][0-9]|18:00))/#),
              DayKey(archiveDate: String(parts.1)) != nil else { return nil }
        let whole = String(parts.1) + "T" + parts.2 + parts.4
        guard let seconds = try? Date.ISO8601FormatStyle().parse(whole) else { return nil }
        let fraction = parts.3.map(String.init) ?? ""
        return (seconds, Int(fraction.padding(toLength: 9, withPad: "0", startingAt: 0)) ?? 0)
    }
}

struct RecordImportSummary: Equatable {
    var added = 0
    var existing = 0
    var draft = 0
    /// Stories that come in (UX v0.8 §7); alone they make the import worth confirming.
    var stories = 0

    var addsSomething: Bool { added + stories > 0 }
}

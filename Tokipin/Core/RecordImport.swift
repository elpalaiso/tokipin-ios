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
        guard let parts = stampParts(stamp) else { return nil }
        guard let seconds = try? Date.ISO8601FormatStyle().parse(parts.date + "T" + parts.clock + parts.zone) else { return nil }
        return (seconds, Int((parts.fraction ?? "").padding(toLength: 9, withPad: "0", startingAt: 0)) ?? 0)
    }

    /// The parts of an `updatedAt` stamp, or nil when it is not one:
    /// `YYYY-MM-DD` (a real day) `T` `HH:MM:SS` (00–23, 00–59, 00–59), an optional `.` and 1–9
    /// digits, then `Z` or `±HH:MM` (up to ±18:00). Read byte by byte: every day of the archive is
    /// checked on each launch, and a Swift Regex match cost about 0.1 ms (≈0.3 s for 3,000 days).
    static func stampParts(_ stamp: String) -> (date: String, clock: String, fraction: String?, zone: String)? {
        let b = Array(stamp.utf8)
        func digit(_ i: Int) -> Int? { i < b.count && b[i] >= 48 && b[i] <= 57 ? Int(b[i] - 48) : nil }
        func two(_ i: Int) -> Int? {
            guard let high = digit(i), let low = digit(i + 1) else { return nil }
            return high * 10 + low
        }
        let dash: UInt8 = 45, colon: UInt8 = 58
        guard b.count >= 20, two(0) != nil, two(2) != nil, b[4] == dash, two(5) != nil, b[7] == dash, two(8) != nil,
              b[10] == UInt8(ascii: "T"),
              let hour = two(11), hour <= 23, b[13] == colon,
              let minute = two(14), minute <= 59, b[16] == colon,
              let second = two(17), second <= 59 else { return nil }
        var i = 19
        var fraction: String?
        if b[i] == UInt8(ascii: ".") {
            var end = i + 1
            while digit(end) != nil { end += 1 }
            guard (1...9).contains(end - i - 1) else { return nil }
            fraction = String(decoding: b[(i + 1)..<end], as: UTF8.self)
            i = end
        }
        guard i < b.count else { return nil }
        let zone: String
        if b[i] == UInt8(ascii: "Z") {
            guard i + 1 == b.count else { return nil }
            zone = "Z"
        } else if b[i] == UInt8(ascii: "+") || b[i] == dash {
            guard i + 6 == b.count, let zoneHour = two(i + 1), b[i + 3] == colon, let zoneMinute = two(i + 4),
                  zoneMinute <= 59, zoneHour <= 17 || (zoneHour == 18 && zoneMinute == 0) else { return nil }
            zone = String(decoding: b[i..<(i + 6)], as: UTF8.self)
        } else {
            return nil
        }
        let date = String(decoding: b[0..<10], as: UTF8.self)
        guard DayKey(archiveDate: date) != nil else { return nil }
        return (date, String(decoding: b[11..<19], as: UTF8.self), fraction, zone)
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

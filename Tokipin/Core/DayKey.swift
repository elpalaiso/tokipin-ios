import Foundation

/// A calendar day independent of time zone, stored as "yyyy-MM-dd".
struct DayKey: Hashable, Comparable, Identifiable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ko_KR")
        calendar.firstWeekday = 1
        // Follows the device: a calendar made once otherwise keeps the time zone the app started
        // in, and "today" would stay on the old zone's day after a flight until the next launch.
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }()

    /// Short weekday names, Sunday first. Localizable (keys weekday.sun … weekday.sat).
    static var weekdaySymbols: [String] { localizedWeekdaySymbols }

    /// Read from the string catalog once: the app's language does not change while it runs, and
    /// every header, week rail and day title asks for these on each render.
    private static let localizedWeekdaySymbols = [
        String(localized: "weekday.sun", defaultValue: "일"),
        String(localized: "weekday.mon", defaultValue: "월"),
        String(localized: "weekday.tue", defaultValue: "화"),
        String(localized: "weekday.wed", defaultValue: "수"),
        String(localized: "weekday.thu", defaultValue: "목"),
        String(localized: "weekday.fri", defaultValue: "금"),
        String(localized: "weekday.sat", defaultValue: "토")
    ]

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(date: Date) {
        let parts = Self.calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    init?(string: String) {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    /// The archive uses a real proleptic Gregorian day in fixed-width ASCII form.
    init?(archiveDate raw: String) {
        guard let key = DayKey(string: raw), (1...9999).contains(key.year), key.string == raw else { return nil }
        let leap = key.year.isMultiple(of: 4) && (!key.year.isMultiple(of: 100) || key.year.isMultiple(of: 400))
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard key.day <= lengths[key.month - 1] else { return nil }
        self = key
    }

    static var today: DayKey { DayKey(date: Date()) }

    var id: String { string }

    var date: Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    /// 0 = Sunday … 6 = Saturday.
    var weekday: Int { Self.calendar.component(.weekday, from: date) - 1 }

    var weekdaySymbol: String { Self.weekdaySymbols[weekday] }

    var monthKey: MonthKey { MonthKey(year: year, month: month) }

    func adding(days: Int) -> DayKey {
        DayKey(date: Self.calendar.date(byAdding: .day, value: days, to: date)!)
    }

    /// Device week start (1 = Sunday, 2 = Monday …), from the region settings even when
    /// the app language is Korean.
    static var deviceFirstWeekday: Int { Calendar.autoupdatingCurrent.firstWeekday }

    /// 0-based column of this day in a week that starts on `firstWeekday`.
    func column(firstWeekday: Int = DayKey.deviceFirstWeekday) -> Int {
        (weekday - (firstWeekday - 1) + 7) % 7
    }

    /// First day of this day's week.
    func weekStart(firstWeekday: Int = DayKey.deviceFirstWeekday) -> DayKey {
        adding(days: -column(firstWeekday: firstWeekday))
    }

    /// The shortest weekday names in the app language (one letter where it has them), Sunday
    /// first: the month view's weekday row when the short names no longer fit (UX v0.9 §3).
    static var veryShortWeekdaySymbols: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = TimeRules.displayLocale
        return calendar.veryShortStandaloneWeekdaySymbols
    }

    static func orderedVeryShortWeekdaySymbols(firstWeekday: Int = DayKey.deviceFirstWeekday) -> [String] {
        let symbols = veryShortWeekdaySymbols
        return (0..<7).map { symbols[($0 + firstWeekday - 1) % 7] }
    }

    /// Weekday names in display order for the given week start.
    static func orderedWeekdaySymbols(firstWeekday: Int = DayKey.deviceFirstWeekday) -> [String] {
        let symbols = weekdaySymbols
        return (0..<7).map { symbols[($0 + firstWeekday - 1) % 7] }
    }

    var string: String { DayKey.fixed(year, month, day, separator: UInt8(ascii: "-")) }

    /// 2026.11.25
    var dotted: String { DayKey.fixed(year, month, day, separator: UInt8(ascii: ".")) }

    /// "2026-11-25" / "2026.11" written digit by digit: these are asked for per cell and per list
    /// row on every render, where `String(format:)` is about ten times slower.
    static func fixed(_ year: Int, _ month: Int, _ day: Int? = nil, separator: UInt8) -> String {
        guard (0...9999).contains(year), (0...99).contains(month), (0...99).contains(day ?? 0) else {
            let mark = String(UnicodeScalar(separator))
            guard let day else { return String(format: "%04d%@%02d", year, mark, month) }
            return String(format: "%04d%@%02d%@%02d", year, mark, month, mark, day)
        }
        let zero = UInt8(ascii: "0")
        var bytes: [UInt8] = [zero + UInt8(year / 1000), zero + UInt8(year / 100 % 10), zero + UInt8(year / 10 % 10),
                              zero + UInt8(year % 10), separator, zero + UInt8(month / 10), zero + UInt8(month % 10)]
        if let day { bytes += [separator, zero + UInt8(day / 10), zero + UInt8(day % 10)] }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Full date for VoiceOver and titles. Korean keeps "2026.11.25(수)"; other languages use the
    /// locale's own date format (e.g. "Wed, Nov 25, 2026").
    var label: String { label(locale: TimeRules.displayLocale) }

    func label(locale: Locale) -> String { DayKey.labeler(locale: locale)(self) }

    /// Full date for VoiceOver in the app language and the person's region
    /// ("Wednesday 25 November 2026", "2026년 11월 25일 수요일").
    var spokenLabel: String { spokenLabel(locale: TimeRules.displayLocale) }

    func spokenLabel(locale: Locale) -> String {
        DayKey.formatter(template: "yMMMMdEEEE", locale: locale).string(from: date)
    }

    /// Formatters are expensive; one per (template, locale), reused on the main actor's renders.
    nonisolated(unsafe) private static var formatters: [String: DateFormatter] = [:]
    private static let formattersLock = NSLock()

    static func formatter(template: String, locale: Locale, fixed: String? = nil) -> DateFormatter {
        let key = template + "|" + (fixed ?? "") + "|" + locale.identifier
        formattersLock.lock()
        defer { formattersLock.unlock() }
        if let cached = formatters[key] { return cached }
        let formatter = DateFormatter()
        formatter.calendar = DayKey.calendar
        formatter.timeZone = .autoupdatingCurrent
        formatter.locale = locale
        formatter.dateFormat = fixed ?? DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: locale)
        formatters[key] = formatter
        return formatter
    }

    /// Builds the label function once per locale (one formatter or one weekday table), so labelling
    /// thousands of days (the search index) doesn't create a formatter per day. The weekday comes
    /// from `locale`, not from the app bundle, so `label(locale: ko)` is Korean in any app language.
    static func labeler(locale: Locale) -> (DayKey) -> String {
        if locale.language.languageCode?.identifier == "ko" {
            var calendar = DayKey.calendar
            calendar.locale = locale
            let symbols = calendar.shortStandaloneWeekdaySymbols
            return { "\($0.dotted)(\(symbols[$0.weekday]))" }
        }
        let formatter = DayKey.formatter(template: "yMMMdEEE", locale: locale)
        return { formatter.string(from: $0.date) }
    }

    static func formatted(_ date: Date, template: String, locale: Locale) -> String {
        formatter(template: template, locale: locale).string(from: date)
    }

    /// 2026.11.25 (수) — editor header.
    var spacedLabel: String { "\(dotted) (\(weekdaySymbol))" }

    static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

extension DayKey: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let key = DayKey(archiveDate: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid day \(raw)")
        }
        self = key
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}

struct MonthKey: Hashable, Comparable, Identifiable, Sendable {
    let year: Int
    let month: Int

    var id: String { DayKey.fixed(year, month, separator: UInt8(ascii: "-")) }

    var firstDay: DayKey { DayKey(year: year, month: month, day: 1) }

    var numberOfDays: Int {
        DayKey.calendar.range(of: .day, in: .month, for: firstDay.date)!.count
    }

    /// 2026.11
    var dotted: String { DayKey.fixed(year, month, separator: UInt8(ascii: ".")) }

    func adding(months: Int) -> MonthKey {
        let total = year * 12 + (month - 1) + months
        return MonthKey(year: total / 12, month: total % 12 + 1)
    }

    /// Day numbers laid out in weeks; nil for leading/trailing blanks. Cached: the month and
    /// year grids ask for every visible month on each render.
    func weeks(firstWeekday: Int = DayKey.deviceFirstWeekday) -> [[Int?]] {
        let key = WeeksKey(month: self, firstWeekday: firstWeekday)
        MonthKey.weeksLock.lock()
        defer { MonthKey.weeksLock.unlock() }
        if let cached = MonthKey.weeksCache[key] { return cached }
        let value = computeWeeks(firstWeekday: firstWeekday)
        MonthKey.weeksCache[key] = value
        return value
    }

    private struct WeeksKey: Hashable { let month: MonthKey; let firstWeekday: Int }
    nonisolated(unsafe) private static var weeksCache: [WeeksKey: [[Int?]]] = [:]
    private static let weeksLock = NSLock()

    private func computeWeeks(firstWeekday: Int) -> [[Int?]] {
        let lead = firstDay.column(firstWeekday: firstWeekday)
        var cells: [Int?] = Array(repeating: nil, count: lead) + (1...numberOfDays).map { $0 }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    static func < (lhs: MonthKey, rhs: MonthKey) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
}

import Foundation

/// One language's sample scene set (tokipin locales/samples/<tag>.json, copied into
/// Resources/SampleScenes.json by tools/sync_sample_scenes.py).
struct SamplePack: Decodable, Sendable {
    struct Scene: Decodable, Sendable {
        let hours: [Int]
        let words: [String]
        let places: [String]
        let emoji: [String]
    }
    struct Featured: Decodable, Sendable {
        let word: String
        let place: String
        let time: String
        let emoji: String
        let note: String
    }
    /// The editor/search example word of this language.
    let firstWord: String
    /// The place the reading article searches for.
    let searchPlace: String
    /// The store hero card.
    let featured: Featured
    let scenes: [String: Scene]
    /// Sample stories by scene id (`SampleGenerator.storyScenes`).
    let stories: [String: String]
}

/// Sample records identical to the homepage trial (tokipin/trial.js + trial-content.js):
/// the same seeded generator and the same per-language scene sets, over the three years ending
/// today. Used by the in-memory first-launch trial and debug fixtures.
enum SampleGenerator {
    /// Every language fills these 28 scene slots; a date rolls a slot, so switching language keeps
    /// the day's scene type, item kinds and item ids (trial-content.js `sceneOrder`).
    static let sceneOrder = [
        "commute", "lunch", "afternoonCoffee", "offWork", "lateWork", "dinnerOut", "soloDinner",
        "workout", "nightIn", "corner", "weekendOut", "chores", "family", "rainyDay", "eveningWalk",
        "homeCooking", "celebration", "movieNight", "hobbyClass", "cafeWork", "sleepless", "payday",
        "liveShow", "phoneCall", "sleepIn", "dayTrip", "tiredDay", "smallTreat",
    ]
    /// Some days of these scenes carry the language's sample story for that scene.
    static let storyScenes = ["offWork", "dinnerOut", "chores", "lateWork", "eveningWalk", "family", "sleepless"]

    /// The web's seeded integer mixer (mulberry32), so a day gets the same entries everywhere.
    struct Random {
        private var seed: Int32

        init(_ seed: Int) { self.seed = Int32(truncatingIfNeeded: seed) }

        mutating func callAsFunction(_ limit: Int) -> Int {
            seed = seed &+ Int32(bitPattern: 0x6d2b79f5)
            var bits = (seed ^ Int32(bitPattern: UInt32(bitPattern: seed) >> 15)) &* (seed | 1)
            bits ^= bits &+ ((bits ^ Int32(bitPattern: UInt32(bitPattern: bits) >> 7)) &* (bits | 61))
            let value = UInt32(bitPattern: bits ^ Int32(bitPattern: UInt32(bitPattern: bits) >> 14))
            return Int(Double(value) / 4294967296 * Double(limit))
        }
    }

    static let arrangements: [[ItemKind]] = [
        [.word], [.emoji], [.place, .word], [.word, .emoji],
        [.word, .place, .emoji], [.time, .place, .word], [.emoji, .word, .time],
        [.word, .emoji, .place, .time], [.time, .word, .place, .emoji],
        [.place, .word, .emoji, .word], [.emoji, .time, .word, .place],
        [.word, .place, .time, .word, .emoji], [.time, .emoji, .word, .place, .word, .emoji]
    ]

    /// Days since 1970-01-01 for a calendar day (the web's numberFromKey).
    static func dayNumber(_ day: DayKey) -> Int {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let date = utc.date(from: DateComponents(year: day.year, month: day.month, day: day.day))!
        return Int((date.timeIntervalSince1970 / 86400).rounded())
    }

    static func day(fromNumber number: Int) -> DayKey {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let parts = utc.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(number) * 86400))
        return DayKey(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    /// One or two spaced quiet dates per nine-day block leave real empty days.
    static func hasSample(_ day: Int) -> Bool {
        let block = Int((Double(day) / 9).rounded(.down))
        let offset = day - block * 9
        var roll = Random(block)
        let first = 1 + roll(7)
        if offset == first { return false }
        if roll(2) == 0 { return true }
        let candidates = [1, 2, 3, 4, 5, 6, 7].filter { abs($0 - first) > 1 }
        return offset != candidates[roll(candidates.count)]
    }

    /// The first sample day of each month (trial.js `monthAnchor`): a full day of a story scene that
    /// always carries its story, so today's and last month's calendars both have one for the
    /// 이야기 tour step. Decided by the date alone.
    static func isMonthAnchor(_ number: Int) -> Bool {
        guard hasSample(number) else { return false }
        let month = day(fromNumber: number).monthKey
        var earlier = number - 1
        while day(fromNumber: earlier).monthKey == month {
            if hasSample(earlier) { return false }
            earlier -= 1
        }
        return true
    }

    /// The scene a date rolls (trial.js `sceneOf`); consumes the first roll of the day.
    private static func scene(of number: Int, roll: inout Random) -> String {
        let index = roll(sceneOrder.count)
        return isMonthAnchor(number) ? storyScenes[index % storyScenes.count] : sceneOrder[index]
    }

    static func items(for key: DayKey, pack: SamplePack = localized, starter: Bool = false) -> [RecordItem] {
        let number = dayNumber(key)
        var roll = Random(number)
        let anchor = !starter && isMonthAnchor(number)
        guard let scene = pack.scenes[scene(of: number, roll: &roll)] else { return [] }
        let sequence: [ItemKind] = starter || anchor ? [.word, .emoji, .place, .time] : arrangements[roll(arrangements.count)]
        var pools: [ItemKind: [String]] = [.word: scene.words, .emoji: scene.emoji, .place: scene.places]
        var items: [RecordItem] = []
        for kind in sequence {
            let value: String
            if kind == .time {
                let from = scene.hours.first ?? 0, to = scene.hours.last ?? from
                let hour = from + roll(to - from + 1)
                value = TimeRules.canonical(hour: hour, minute: roll(12) * 5)
            } else {
                guard var pool = pools[kind], !pool.isEmpty else { continue }
                value = pool.remove(at: roll(pool.count))
                pools[kind] = pool
            }
            let id = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012llx", UInt64(truncatingIfNeeded: number * 16 + items.count) & 0xffffffffffff))!
            items.append(RecordItem(id: id, kind: kind, value: value))
        }
        return items
    }

    /// The sample story of a sample day (trial.js `sampleStory`): days of a story scene with two or
    /// more moments carry it three times in four (a second seed, so the moments stay the same),
    /// and each month's anchor day always does.
    static func story(for key: DayKey, pack: SamplePack = localized) -> String? {
        let number = dayNumber(key)
        var roll = Random(number)
        let sceneID = scene(of: number, roll: &roll)
        guard storyScenes.contains(sceneID), items(for: key, pack: pack).count >= 2 else { return nil }
        if !isMonthAnchor(number) {
            var second = Random(Int(Int32(truncatingIfNeeded: number) ^ 0x5bd1e995))
            if second(4) == 0 { return nil }
        }
        guard let story = pack.stories[sceneID], !story.isEmpty else { return nil }
        return story
    }

    /// Three years ending today, like the homepage trial.
    static func archive(today: DayKey = .today, years: Int = 3, pack: SamplePack = localized) -> RecordArchive {
        let start = firstDay(today: today, years: years)
        var days: [RecordArchive.Day] = []
        for number in dayNumber(start)...dayNumber(today) where hasSample(number) {
            let key = day(fromNumber: number)
            days.append(.init(date: key, items: items(for: key, pack: pack), updatedAt: key.date, story: story(for: key, pack: pack)))
        }
        return RecordArchive(days: days)
    }

    /// The day after the same date `years` earlier (the web's firstDay uses 3).
    /// `years: 10` is the shared large-data seed for performance checks.
    static func firstDay(today: DayKey, years: Int = 3) -> DayKey {
        let last = MonthKey(year: today.year - years, month: today.month).numberOfDays
        let anniversary = DayKey(year: today.year - years, month: today.month, day: min(today.day, last))
        return day(fromNumber: dayNumber(anniversary) + 1)
    }

    /// Scene sets of all app languages, keyed by localization id (ko, en, es, zh-Hant, zh-HK …).
    static let packs: [String: SamplePack] = {
        struct File: Decodable { let packs: [String: SamplePack] }
        guard let url = Bundle.main.url(forResource: "SampleScenes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [:] }
        return file.packs
    }()

    /// The set for a localization id, falling back to English like the web.
    static func pack(for language: String) -> SamplePack {
        packs[language] ?? packs["en"] ?? packs.values.first!
    }

    /// The set of the language the app is shown in.
    static let localized = pack(for: Bundle.main.preferredLocalizations.first ?? "en")
}

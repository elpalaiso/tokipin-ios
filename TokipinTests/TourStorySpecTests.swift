import XCTest
@testable import Tokipin

/// UX v0.12 tour story groups, against `TourStory` (the port of
/// ../tokipin/native-spec/v0.12/tour-story.cjs). The file is the one `NativeUXSpecTests` pins.
@MainActor
final class TourStorySpecTests: XCTestCase {
    static let groups: Set<String> = ["tourAfterPickDay", "tourPickDayNext", "tourStoryTarget", "tourStoryEvent", "tourStoryReveal"]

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

    private func number(_ value: Any?) -> CGFloat { CGFloat((value as? NSNumber)?.doubleValue ?? 0) }
    private func day(_ value: Any?) -> DayKey { DayKey(string: value as? String ?? "")! }
    private func month(_ value: Any?) -> MonthKey { day("\(value as? String ?? "")-01").monthKey }

    func testConstantsMatchTheDocument() throws {
        let t = try XCTUnwrap(spec()["tourStory"] as? [String: Any])
        XCTAssertEqual(t["order"] as? [String], ["pickDay", "story", "end"])
        XCTAssertEqual(t["step"] as? String, SampleTour.Cue.story.rawValue)
        XCTAssertEqual(t["after"] as? String, SampleTour.Cue.pickDay.rawValue)
        XCTAssertEqual(number(t["highlightWidth"]), TourStory.highlightWidth)
        XCTAssertEqual(number(t["highlightRadius"]), TourStory.highlightRadius)
        XCTAssertEqual(t["highlightRole"] as? String, "accent.fill")
        XCTAssertEqual(number(t["storyInset"]), TourStory.storyInset)
        XCTAssertEqual(number(t["promptWidth"]), TourStory.promptWidth)
        XCTAssertEqual(number(t["revealMargin"]), TourStory.revealMargin)
    }

    /// The cue in every language matches the string catalog (Apple ids: es, zh-Hant, zh-HK).
    func testCuesMatchTheCatalog() throws {
        let t = try XCTUnwrap(spec()["tourStory"] as? [String: Any])
        let cues = try XCTUnwrap(t["cues"] as? [String: String])
        XCTAssertEqual(cues.count, 17)
        let key = try XCTUnwrap(t["cue"] as? String)
        let apple = ["es-ES": "es", "zh-Hant-TW": "zh-Hant", "zh-Hant-HK": "zh-HK"]
        let bundle = Bundle(for: RecordStore.self)
        for (lang, text) in cues {
            let id = apple[lang] ?? lang
            let path = try XCTUnwrap(bundle.path(forResource: id, ofType: "lproj"), id)
            let value = try XCTUnwrap(Bundle(path: path)).localizedString(forKey: key, value: nil, table: nil)
            XCTAssertEqual(value, text, lang)
        }
    }

    func testAfterPickDayCases() throws {
        for c in try cases("tourAfterPickDay") {
            XCTAssertEqual(TourStory.afterPickDay(itemCount: c.given["itemCount"] as? Int ?? 0).rawValue, c.expected["step"] as? String, c.id)
        }
    }

    func testPickDayNextCases() throws {
        for c in try cases("tourPickDayNext") {
            let days = (c.given["days"] as? [[String: Any]] ?? []).map { (day: day($0["day"]), story: $0["story"] as? Bool ?? false) }
            let next = TourStory.pickDayNext(month: month(c.given["month"]), today: day(c.given["today"]), days: days)
            XCTAssertEqual(next.open, day(c.expected["open"]), c.id)
            XCTAssertEqual(next.storyDay, c.expected["storyDay"] as? Bool, c.id)
        }
    }

    func testTargetCases() throws {
        for c in try cases("tourStoryTarget") {
            let target = TourStory.target(itemCount: c.given["itemCount"] as? Int ?? 0, hasStory: c.given["hasStory"] as? Bool ?? false)
            XCTAssertEqual(target?.rawValue, c.expected["target"] as? String, c.id)
            if let inset = c.expected["inset"] { XCTAssertEqual(number(inset), TourStory.storyInset, c.id) }
            if let width = c.expected["width"] { XCTAssertEqual(number(width), TourStory.promptWidth, c.id) }
        }
    }

    func testEventCases() throws {
        for c in try cases("tourStoryEvent") {
            let event = try XCTUnwrap(TourStory.Event(rawValue: c.given["event"] as? String ?? ""), c.id)
            let result = TourStory.event(event)
            XCTAssertEqual(result.step.rawValue, c.expected["step"] as? String, c.id)
            XCTAssertEqual(result.opensWriter, c.expected["opensWriter"] as? Bool, c.id)
        }
    }

    func testRevealCases() throws {
        for c in try cases("tourStoryReveal") {
            let g = c.given
            let r = TourStory.reveal(targetTop: number(g["targetTop"]), targetBottom: number(g["targetBottom"]),
                                     viewTop: number(g["viewTop"]), viewBottom: number(g["viewBottom"]),
                                     reduceMotion: g["reduceMotion"] as? Bool ?? false)
            XCTAssertEqual(r.scrollBy, number(c.expected["scrollBy"]), c.id)
            XCTAssertEqual(r.animated, c.expected["animated"] as? Bool, c.id)
        }
    }
}

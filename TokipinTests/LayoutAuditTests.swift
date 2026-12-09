import XCTest
import SwiftUI
import UIKit
@testable import Tokipin

/// Automatic screen checks for width × text size (tokipin `native-spec/proposals/responsive-layout.md`,
/// stage 2). Each screen is drawn in the test host's window at pane widths 300–500 and at text sizes
/// from the default to the largest accessibility size, and every piece of brand text is checked:
/// no two overlap, none is cut short, none runs off the window. The language is the test run's
/// (`xcodebuild test -testLanguage de` etc.); run it at least in ko, de and th.
///
/// Calendars and the month rail keep their text limit until stage 3, so at the accessibility sizes
/// they are drawn as at xxxLarge; what is checked there is that the limit holds them together.
@MainActor
final class LayoutAuditTests: XCTestCase {
    private var window: UIWindow!
    private var previousRoot: UIViewController?
    private var previousFrame: CGRect = .zero

    static let widths: [CGFloat] = [300, 320, 360, 390, 500]
    static let sizes: [DynamicTypeSize] = [.large, .xxxLarge, .accessibility1, .accessibility3, .accessibility5]
    static let day = DayKey(year: 2026, month: 11, day: 25)

    override func setUp() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = try XCTUnwrap(scene.windows.first { $0.isKeyWindow } ?? scene.windows.first)
        previousRoot = window.rootViewController
        previousFrame = window.frame
        LayoutAudit.isRecording = true
    }

    override func tearDown() async throws {
        LayoutAudit.isRecording = false
        LayoutAudit.reset()
        if let window {
            window.rootViewController = previousRoot
            window.frame = previousFrame
        }
    }

    // MARK: Environment

    private struct Environment {
        let store: RecordStore
        let app: AppModel
        let usage: UsageAnalytics
        let timeItem: UUID
    }

    private func makeEnvironment() async throws -> Environment {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = RecordStore(directory: directory, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await store.load()
        let time = RecordItem(kind: .time, value: "07:30")
        // A long word, several items, a place and a time, and an emoji: the card and row shapes
        // that larger text breaks first.
        try store.save(day: Self.day, items: [
            RecordItem(kind: .word, value: "살구잼"), RecordItem(kind: .place, value: "망원 한강공원 산책로"),
            time, RecordItem(kind: .emoji, value: "🍑"),
            RecordItem(kind: .word, value: "오래도록기억하고싶은저녁"), RecordItem(kind: .word, value: "바람")
        ])
        for (day, value) in [(3, "첫눈"), (12, "도서관"), (18, "따뜻한 보리차"), (24, "산책")] {
            try store.save(day: DayKey(year: 2026, month: 11, day: day), items: [RecordItem(kind: .word, value: value)])
        }
        try store.save(day: DayKey(year: 2026, month: 10, day: 9), items: [RecordItem(kind: .word, value: "단풍")])
        try store.save(day: DayKey(year: 2026, month: 12, day: 1), items: [RecordItem(kind: .word, value: "12월")])
        let usage = UsageAnalytics(directory: directory.appendingPathComponent("usage"), client: UsageAnalyticsClient(
            available: false, setEnabled: { _ in }, recordSave: {}))
        return Environment(store: store, app: AppModel(), usage: usage, timeItem: time.id)
    }

    // MARK: Running

    private struct Combination: CustomStringConvertible {
        let width: CGFloat
        let size: DynamicTypeSize
        var description: String { "\(Int(width))pt \(size)" }
    }

    /// Draws `screen` at every width and text size and fails with each problem found.
    /// `known`: `File.swift:line` of text with a problem left for a later stage; reported as an
    /// expected failure, so the check still shows it without failing the run.
    private func audit<V: View>(_ name: String, widths: [CGFloat] = widths, sizes: [DynamicTypeSize] = sizes,
                                known: [String] = [], _ screen: @escaping (Environment) -> V) async throws {
        var report: [String] = []
        let height = max(previousFrame.height, 700)
        for width in widths {
            for size in sizes {
                let env = try await makeEnvironment()
                LayoutAudit.reset()
                window.frame = CGRect(x: 0, y: 0, width: width, height: height)
                window.rootViewController = UIHostingController(rootView: screen(env)
                    .environment(env.store).environment(env.app).environment(env.usage)
                    .barPane()
                    .dynamicTypeSize(size)
                    .background(BrandBackground()))
                window.makeKeyAndVisible()
                window.layoutIfNeeded()
                try? await Task.sleep(for: .milliseconds(450))
                // A screen that animates in on appear (the editor's selection header) can still be
                // mid-transition here: look once more before reporting, so only what stays counts.
                if !LayoutAudit.problems(in: window.bounds).isEmpty {
                    try? await Task.sleep(for: .milliseconds(900))
                }
                let combination = Combination(width: width, size: size)
                for problem in LayoutAudit.problems(in: window.bounds) {
                    report.append("\(combination): \(problem)")
                }
            }
        }
        // One line per distinct problem, with every combination it shows in.
        for line in Self.grouped(report) {
            if let source = known.first(where: { line.contains($0) }) {
                XCTExpectFailure("\(source): stage 3 (calendar-large-text)", strict: false) { XCTFail("\(name): \(line)") }
            } else {
                XCTFail("\(name): \(line)")
            }
        }
    }

    private static func grouped(_ lines: [String]) -> [String] {
        var order: [String] = []
        var seen: [String: [String]] = [:]
        var example: [String: String] = [:]
        for line in lines {
            guard let split = line.range(of: ": ") else { continue }
            let combination = String(line[..<split.lowerBound])
            var problem = String(line[split.upperBound...])
            // The frame in the detail differs by width; group by kind and sources.
            let full = problem
            if let paren = problem.range(of: " (") ?? problem.range(of: " needs") { problem = String(problem[..<paren.lowerBound]) }
            if seen[problem] == nil { order.append(problem); example[problem] = "\(combination) \(full)" }
            if !(seen[problem] ?? []).contains(combination) { seen[problem, default: []].append(combination) }
        }
        return order.map { "\($0) — at \(seen[$0]!.joined(separator: ", ")); e.g. \(example[$0]!)" }
    }

    private func explore(_ env: Environment, level: ExploreLevel) -> some View {
        env.app.setNavigationStateForTests(level: level, dayReturnLevel: .month, selectedDay: Self.day,
                                           recordsMonth: Self.day.monthKey)
        return ExploreView()
    }

    // MARK: Screens

    func testYear() async throws {
        // Y-C (dots instead of day numbers when they do not fit) is stage 3. Measured here: at 300
        // the 7pt numbers are clipped even at the default text size, and at 320 from xxxLarge.
        try await audit("연 보기", known: ["YearView.swift:158"]) { self.explore($0, level: .year) }
    }

    func testMonth() async throws {
        try await audit("월 보기") { self.explore($0, level: .month) }
    }

    func testRecordedDays() async throws {
        try await audit("기록한 날") { self.explore($0, level: .records) }
    }

    func testDay() async throws {
        try await audit("날짜 보기") { self.explore($0, level: .day) }
    }

    func testSearch() async throws {
        try await audit("검색") { env in
            env.app.isSearching = true
            env.app.searchQuery = "살구"
            env.app.searchHighlight = UUID()   // keeps the field from taking the keyboard
            return SearchView()
        }
    }

    func testEditor() async throws {
        try await audit("편집기") { _ in EditorView(day: Self.day, focusItem: nil, startsWithKeyboard: false, allowsKeyboard: false) }
    }

    func testEditorEmptyDay() async throws {
        try await audit("편집기 (빈 날)") { _ in
            EditorView(day: DayKey(year: 2026, month: 11, day: 26), focusItem: nil, startsWithKeyboard: false, allowsKeyboard: false)
        }
    }

    func testEditorSelection() async throws {
        try await audit("편집기 선택") { _ in
            EditorView(day: Self.day, focusItem: nil, startsWithKeyboard: false, allowsKeyboard: false, startsSelecting: true)
        }
    }

    func testEditorTimePanel() async throws {
        try await audit("편집기 시간") { env in
            EditorView(day: Self.day, focusItem: env.timeItem, startsWithKeyboard: false, allowsKeyboard: false)
        }
    }

    func testDatePicker() async throws {
        try await audit("날짜 선택") { _ in
            EntryDatePicker(current: Self.day, today: DayKey(year: 2026, month: 12, day: 5), onCancel: {}, onConfirm: { _ in })
        }
    }

    func testDeleteSheet() async throws {
        try await audit("삭제 시트") { _ in DeleteDaySheet(day: Self.day, count: 6, delete: {}, cancel: {}) }
    }

    func testSettings() async throws {
        try await audit("설정") { _ in SettingsView() }
    }

    func testFeedback() async throws {
        try await audit("의견 보내기") { _ in FeedbackView() }
    }

    func testToastAndHint() async throws {
        try await audit("알림 줄") { _ in
            return VStack(spacing: 12) {
                Spacer()
                TourHint(title: "아래 도구에서 이모지를 골라 보세요.", editor: true) {}
                UndoToast(message: String(localized: "조각을 삭제했어요.")) {}
            }
        }
    }
}

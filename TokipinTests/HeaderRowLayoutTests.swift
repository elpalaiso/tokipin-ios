import SwiftUI
import XCTest
@testable import Tokipin

/// UX v0.6 §2–5 on screen: `HeaderRow` laid out in panes 300–475.5 wide with the real buttons and
/// fonts, checked by the frames SwiftUI gave each element. The rule itself is covered case by case
/// in `NativeUXSpecTests`; this checks that the views hand it the right measured widths.
@MainActor
final class HeaderRowLayoutTests: XCTestCase {
    private final class Frames { var value: [String: CGRect] = [:] }

    fileprivate struct FrameKey: PreferenceKey {
        static let defaultValue: [String: CGRect] = [:]
        static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
            value.merge(nextValue()) { $1 }
        }
    }

    private static let widths: [CGFloat] = [300, 320, 339, 360, 390, 475.5]
    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    private func lay<V: View>(_ width: CGFloat, @ViewBuilder _ content: () -> V) -> [String: CGRect] {
        let frames = Frames()
        let root = VStack(spacing: 0) {
            content().coordinateSpace(name: "row")
            Spacer(minLength: 0)
        }
        .frame(width: width, height: 300, alignment: .top)
        .onPreferenceChange(FrameKey.self) { frames.value = $0 }
        let host = UIHostingController(rootView: root)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 300))
        window.rootViewController = host
        window.isHidden = false
        self.window = window
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        return frames.value
    }

    private static let date = "2026.11.25"

    private func editorHeader(more: Bool) -> some View {
        HeaderRow(gap: ScreenChrome.editorActionGap, centreIdeal: ScreenChrome.dateCapsuleWidth,
                  centreMin: EditorDateCapsule.minWidth(for: Self.date)) {
            CircleIconButton(accessibilityLabel: "back", size: ScreenChrome.buttonSize, action: {}) { Color.clear }
                .tagged("back").headerRow(.leading)
            HStack(spacing: ScreenChrome.editorActionGap) {
                if more { CircleIconButton(accessibilityLabel: "more", size: ScreenChrome.buttonSize, action: {}) { Color.clear } }
                CircleIconButton(accessibilityLabel: "check", size: ScreenChrome.buttonSize, action: {}) { Color.clear }
            }
            .tagged("actions").headerRow(.trailing)
            EditorDateCapsule(date: Self.date).tagged("date").headerRow(.centre)
        }
    }

    func testEditorHeaderOnScreenMatchesTheRuleAtEveryWidth() throws {
        let gap = ScreenChrome.editorActionGap
        let tightest = EditorDateCapsule.minWidth(for: Self.date)
        XCTAssertGreaterThan(tightest, 70, "the date was measured")
        XCTAssertLessThanOrEqual(tightest, 100, "the date with 8 on each side fits beside ⋯ in a 300 wide pane")
        for width in Self.widths + [280] {
            for more in [true, false] {
                let at = "\(width) more=\(more)"
                let frames = lay(width) { self.editorHeader(more: more) }
                let back = try XCTUnwrap(frames["back"], at), actions = try XCTUnwrap(frames["actions"], at)
                let date = try XCTUnwrap(frames["date"], at)
                let rule = ScreenChrome.editorHeader(width: width, hasSelectableItems: more, capsuleMinWidth: tightest)
                XCTAssertEqual(back.minX, ScreenChrome.edgeInset, accuracy: 0.5, at)
                XCTAssertEqual(actions.maxX, width - ScreenChrome.edgeInset, accuracy: 0.5, at)
                XCTAssertEqual(actions.minX, rule.more ?? rule.check, accuracy: 0.5, at)
                XCTAssertEqual(date.minX, rule.dateCapsuleX, accuracy: 0.5, at)
                XCTAssertEqual(date.width, rule.dateCapsuleWidth, accuracy: 0.5, at)
                XCTAssertGreaterThanOrEqual(date.width, tightest - 0.5, "\(at) never narrower than its date")
                if rule.dateCapsuleRow == 1 {
                    XCTAssertEqual(date.midY, back.midY, accuracy: 0.5, "\(at) on the buttons' row")
                    XCTAssertGreaterThanOrEqual(date.minX - back.maxX, gap - 0.5, "\(at) clear of back")
                    XCTAssertGreaterThanOrEqual(actions.minX - date.maxX, gap - 0.5, "\(at) clear of ⋯ / ✓")
                } else {
                    XCTAssertGreaterThanOrEqual(date.minY, back.maxY, "\(at) under the buttons")
                    XCTAssertEqual(date.midX, width / 2, accuracy: 0.5, at)
                }
            }
        }
        // With ⋯ the capsule stays on the buttons' row at 320 and 300; only a narrower pane puts it below.
        for width in [300, 320, 360] as [CGFloat] {
            XCTAssertEqual(ScreenChrome.editorHeader(width: width, hasSelectableItems: true, capsuleMinWidth: tightest).dateCapsuleRow, 1, "\(width)")
        }
        XCTAssertEqual(ScreenChrome.editorHeader(width: 280, hasSelectableItems: true, capsuleMinWidth: tightest).dateCapsuleRow, 2)
    }

    /// The bars keep the design size at every system text size (UX v0.6 §1).
    func testBarTextIgnoresTheSystemTextSize() {
        let base = BrandFont.uiFont(15, .medium, scaling: .fixed)
        XCTAssertEqual(base.pointSize, 15)
        let large = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        XCTAssertEqual(UIFontMetrics.default.scaledFont(for: base, compatibleWith: large).pointSize > 15, true, "the metrics do scale here")
        var limited: CGFloat = 0, fixed: CGFloat = 0
        large.performAsCurrent {
            limited = BrandFont.uiFont(15, .medium).pointSize
            fixed = BrandFont.uiFont(15, .medium, scaling: .fixed).pointSize
        }
        XCTAssertEqual(fixed, 15)
        XCTAssertGreaterThanOrEqual(limited, 15)
    }

    /// In a pane with room the bars' text grows up to xxxLarge; in a phone-width pane it stays the
    /// design size (UX v0.6 §1, `barTextScale`).
    func testBarTextGrowsOnlyInAPaneWithRoom() {
        let phone = BrandFont.barScaling(paneWidth: 402), wide = BrandFont.barScaling(paneWidth: 640)
        XCTAssertEqual(phone, .fixed)
        XCTAssertEqual(wide, .barGrowing)
        let limit = UIFontMetrics.default.scaledValue(for: 15, compatibleWith: UITraitCollection(preferredContentSizeCategory: .extraExtraExtraLarge))
        XCTAssertGreaterThan(limit, 15)
        let ax5 = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        XCTAssertEqual(BrandFont.uiFont(15, .medium, scaling: phone, compatibleWith: ax5).pointSize, 15)
        XCTAssertEqual(BrandFont.uiFont(15, .medium, scaling: wide, compatibleWith: ax5).pointSize, limit, accuracy: 0.01)
        // Smaller system text never shrinks a bar, and the default size changes nothing anywhere.
        for category in [UIContentSizeCategory.extraSmall, .large] {
            let traits = UITraitCollection(preferredContentSizeCategory: category)
            XCTAssertEqual(BrandFont.uiFont(15, .medium, scaling: wide, compatibleWith: traits).pointSize, 15, category.rawValue)
        }
        XCTAssertEqual(BrandFont.barValue(150, scaling: phone, for: .accessibility5), 150)
        XCTAssertGreaterThan(BrandFont.barValue(150, scaling: wide, for: .accessibility5), 150)
        XCTAssertEqual(BrandFont.barValue(150, scaling: wide, for: .large), 150)
    }

    private func selectionHeader(cancel: String, count: String, delete: String) -> some View {
        HeaderRow {
            GlassCapsuleButton(title: LocalizedStringKey(cancel), bar: true) {}.fixedSize().tagged("cancel").headerRow(.leading)
            Text(verbatim: count).font(.brand(16, .medium, scaling: .fixed)).lineLimit(1).tagged("count").headerRow(.centre)
            GlassCapsuleButton(title: LocalizedStringKey(delete), tone: .destructive, bar: true) {}.fixedSize().tagged("delete").headerRow(.trailing)
        }
    }

    func testSelectionHeaderKeepsTheCountClearOrPutsItBelow() throws {
        let labels = [("취소", "3개 선택", "삭제"), ("Abbrechen", "3 ausgewählt", "Löschen"),
                      ("Cancelar", "Elementos seleccionados: 3", "Eliminar")]
        var dropped = 0
        for width in Self.widths {
            for (cancel, count, delete) in labels {
                let at = "\(width) \(count)"
                let frames = lay(width) { self.selectionHeader(cancel: cancel, count: count, delete: delete) }
                let c = try XCTUnwrap(frames["cancel"], at), n = try XCTUnwrap(frames["count"], at), d = try XCTUnwrap(frames["delete"], at)
                XCTAssertEqual(c.minX, ScreenChrome.edgeInset, accuracy: 0.5, at)
                XCTAssertEqual(d.maxX, width - ScreenChrome.edgeInset, accuracy: 0.5, at)
                XCTAssertGreaterThanOrEqual(d.minX - c.maxX, 0, "\(at) the buttons do not overlap")
                if abs(n.midY - c.midY) < 1 {
                    XCTAssertGreaterThanOrEqual(n.minX - c.maxX, ScreenChrome.rowGap - 0.5, at)
                    XCTAssertGreaterThanOrEqual(d.minX - n.maxX, ScreenChrome.rowGap - 0.5, at)
                } else {
                    dropped += 1
                    XCTAssertGreaterThanOrEqual(n.minY, c.maxY, "\(at) under the buttons")
                    XCTAssertGreaterThanOrEqual(n.minX, ScreenChrome.edgeInset - 0.5, at)
                    XCTAssertLessThanOrEqual(n.maxX, width - ScreenChrome.edgeInset + 0.5, at)
                }
            }
        }
        XCTAssertGreaterThan(dropped, 0, "the long Spanish count leaves the row in a narrow pane")
        let korean = lay(300) { self.selectionHeader(cancel: "취소", count: "3개 선택", delete: "삭제") }
        XCTAssertEqual(try XCTUnwrap(korean["count"]).midY, try XCTUnwrap(korean["cancel"]).midY, accuracy: 1, "Korean fits at 300")
    }

    private func dateHeader(title: String, tools: Int) -> some View {
        HeaderRow(trailingNarrows: true) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left").font(.system(size: 15, weight: .medium))
                Text(verbatim: title).font(.brand(17, .medium, relativeTo: .headline, scaling: .fixed)).lineLimit(1)
            }
            .padding(.leading, 14).padding(.trailing, 18)
            .frame(minWidth: 44, minHeight: 44)
            .tagged("back").headerRow(.leading)
            GlassToolGroup {
                ForEach(0..<tools, id: \.self) { index in HeaderIcon(systemName: "gearshape").tagged("tool\(index)") }
            }
            .tagged("tools").headerRow(.trailing)
        }
    }

    func testDateHeaderNarrowsTheToolsBeforePuttingThemBelow() throws {
        for width in Self.widths + [270] {
            for tools in [3, 4] {
                let at = "\(width) tools=\(tools)"
                let natural = CGFloat(tools) * 44 + 8, narrowest = CGFloat(tools) * HeaderIcon.minWidth + 8
                let frames = lay(width) { self.dateHeader(title: "2026.11", tools: tools) }
                let back = try XCTUnwrap(frames["back"], at), group = try XCTUnwrap(frames["tools"], at)
                let rule = ScreenChrome.dateHeaderRow(width: width, backWidth: back.width, toolsWidth: natural, toolsMinWidth: narrowest)
                XCTAssertEqual(back.minX, ScreenChrome.edgeInset, accuracy: 0.5, at)
                XCTAssertEqual(group.maxX, width - ScreenChrome.edgeInset, accuracy: 0.5, at)
                XCTAssertEqual(group.width, rule.toolsWidth, accuracy: 0.5, at)
                XCTAssertEqual(group.height, 44, accuracy: 0.5, "\(at) the height stays")
                // The slots share the capsule evenly, each 36 to 44 wide.
                for index in 0..<tools {
                    let slot = try XCTUnwrap(frames["tool\(index)"], at)
                    XCTAssertEqual(slot.width, (group.width - 8) / CGFloat(tools), accuracy: 0.5, at)
                    XCTAssertGreaterThanOrEqual(slot.width, HeaderIcon.minWidth - 0.5, at)
                    XCTAssertGreaterThanOrEqual(slot.minX, group.minX, at)
                    XCTAssertLessThanOrEqual(slot.maxX, group.maxX + 0.5, at)
                }
                if rule.toolsRow == 1 {
                    XCTAssertEqual(group.midY, back.midY, accuracy: 0.5, at)
                    XCTAssertGreaterThanOrEqual(group.minX - back.maxX, ScreenChrome.rowGap - 0.5, at)
                } else {
                    XCTAssertGreaterThanOrEqual(group.minY, back.maxY, "\(at) under the back capsule")
                    XCTAssertEqual(group.width, natural, accuracy: 0.5, "\(at) at full width below")
                }
            }
        }
        // Four tools beside "‹ 2026.11" share one row at 320 and at 300; only a narrower pane puts them below.
        for width in [300, 320, 390] as [CGFloat] {
            let frames = lay(width) { self.dateHeader(title: "2026.11", tools: 4) }
            let back = try XCTUnwrap(frames["back"]), tools = try XCTUnwrap(frames["tools"])
            XCTAssertEqual(tools.midY, back.midY, accuracy: 1, "\(width) back \(back) tools \(tools)")
        }
        let narrow = lay(270) { self.dateHeader(title: "2026.11", tools: 4) }
        let narrowBack = try XCTUnwrap(narrow["back"]), narrowTools = try XCTUnwrap(narrow["tools"])
        XCTAssertGreaterThanOrEqual(narrowTools.minY, narrowBack.maxY, "back \(narrowBack) tools \(narrowTools)")
    }
}

private extension View {
    func tagged(_ id: String) -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: HeaderRowLayoutTests.FrameKey.self, value: [id: proxy.frame(in: .named("row"))])
        })
    }
}

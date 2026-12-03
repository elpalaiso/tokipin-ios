import CoreGraphics

/// Native UX v0.5 · the screen chrome approved in Figma on 2026-12-03. A port of
/// ../tokipin/native-spec/v0.5/chrome.cjs; NativeUXSpecTests runs the shared cases
/// (dateHeaders, editorHeader, sheetChrome, deleteDaySheet) against it, and the views read their
/// sizes and rules from here.
enum ScreenChrome {
    /// Space between the window (or pane) edge and the first or last header control.
    static let edgeInset: CGFloat = 16
    /// Round glass button in the editor (back, ⋯, ✓).
    static let buttonSize: CGFloat = 48
    /// Space between ⋯ and ✓ in the editor.
    static let editorActionGap: CGFloat = 8
    /// The editor's date capsule (date and ⌄).
    static let dateCapsuleWidth: CGFloat = 150
    static let dateCapsuleHeight: CGFloat = 48
    /// The glass back capsule and the tools capsule.
    static let headerCapsuleHeight: CGFloat = 44
    /// Selected month in the 기록한 날 month rail.
    static let monthRailCapsule = CGSize(width: 48, height: 34)
    /// Delete-day sheet buttons.
    static let deleteButtonHeight: CGFloat = 52
    static let cancelButtonHeight: CGFloat = 48
    static let destructiveTone: UInt32 = 0xFFD0C5
    static let cancelTone: UInt32 = 0xDCE2E7

    // MARK: Explore header (one column)

    enum Tool: String { case views, search, settings, more }

    struct Header: Equatable {
        /// The glass back capsule's label ("2026.11", "2026"); nil in 연간.
        var backLabel: String?
        var tools: [Tool]
        var companion: String
    }

    /// Back capsule on the leading side with the parent period, one tools capsule on the trailing
    /// side (with ⋯ on a day that has records). No centre title, and 월간 has no big month title.
    static func header(level: ExploreLevel, selectedDay: DayKey, committedMonth: MonthKey,
                       visibleMonth: MonthKey, dayHasRecords: Bool) -> Header {
        let tools: [Tool] = [.views, .search, .settings]
        return switch level {
        case .day: Header(backLabel: DateHeader.day(selectedDay), tools: dayHasRecords ? tools + [.more] : tools,
                          companion: "selectedDayInWeekRail")
        case .records: Header(backLabel: DateHeader.year(committedMonth), tools: tools, companion: "monthRail")
        case .month: Header(backLabel: DateHeader.year(visibleMonth), tools: tools, companion: "monthAboveFirstDayColumn")
        case .year: Header(backLabel: nil, tools: tools, companion: "twelveMonthGrid")
        }
    }

    // MARK: Editor top bar

    struct EditorHeader: Equatable {
        /// Leading edge of the date capsule.
        var dateCapsuleX: CGFloat
        /// Whether the capsule had to leave the centre to clear ⋯ / ✓.
        var shifted: Bool
        /// Leading edges of ⋯ (nil when nothing can be selected) and ✓.
        var more: CGFloat?
        var check: CGFloat
        /// `ScreenChrome.dateCapsuleWidth`, or less in a pane too narrow to hold it between back and ⋯ / ✓.
        var dateCapsuleWidth: CGFloat = ScreenChrome.dateCapsuleWidth
        var dateCapsuleCenterX: CGFloat { dateCapsuleX + dateCapsuleWidth / 2 }
    }

    /// Back, the date capsule centred on the pane, then ⋯ and ✓ 8 apart. The capsule moves toward
    /// the leading side only as far as it must to clear ⋯ or ✓, and never past the back button.
    ///
    /// Not in the shared reference (its cases start at 360): below 334 with ⋯ (278 without) the
    /// capsule no longer fits between back and ⋯ / ✓, so it gets narrower instead of running under
    /// them. That is the day pane of a 600–667 wide window and a 320 wide screen.
    ///
    /// `capsuleWidth` is the width the capsule wants: 150, or more with larger text. It still
    /// never gets wider than the room between back and ⋯ / ✓.
    static func editorHeader(width: CGFloat, hasSelectableItems: Bool, capsuleWidth: CGFloat = dateCapsuleWidth) -> EditorHeader {
        let check = width - edgeInset - buttonSize
        let more: CGFloat? = hasSelectableItems ? check - editorActionGap - buttonSize : nil
        let limit = more ?? check
        let minX = edgeInset + buttonSize
        let room = limit - minX
        // Grown past 150 it keeps the action gap on both sides; at 150 or less it may touch, as in the reference.
        let grown = max(dateCapsuleWidth, min(capsuleWidth, room - 2 * editorActionGap))
        let capsule = max(0, min(grown, room))
        let centred = width / 2 - capsule / 2
        let pad = capsule > dateCapsuleWidth ? editorActionGap : 0
        let x = max(minX + pad, min(centred, limit - pad - capsule))
        return EditorHeader(dateCapsuleX: x, shifted: x != centred, more: more, check: check, dateCapsuleWidth: capsule)
    }

    // MARK: Sheets

    enum Sheet { case settings, tourGuideClose, startOwnRecords }
    enum Dismiss: String { case handle, scrimTap, swipeDown, systemBack }

    struct SheetRules: Equatable {
        var closeButton: Bool
        var handle: Bool
        var dismiss: [Dismiss]
        var canDismiss: Bool { !dismiss.isEmpty }
    }

    /// No sheet has a × any more. Settings and the tour's guide sheet close by the handle, the scrim,
    /// a swipe or system back; '내 기록 시작' has only 시작 and cannot be dismissed.
    static func sheet(_ sheet: Sheet) -> SheetRules {
        switch sheet {
        case .settings, .tourGuideClose:
            SheetRules(closeButton: false, handle: true, dismiss: [.handle, .scrimTap, .swipeDown, .systemBack])
        case .startOwnRecords:
            SheetRules(closeButton: false, handle: false, dismiss: [])
        }
    }
}

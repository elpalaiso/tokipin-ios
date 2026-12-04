import CoreGraphics

/// Native UX v0.6 · the screen chrome. A port of ../tokipin/native-spec/v0.6/chrome.cjs;
/// NativeUXSpecTests runs the shared cases (fitRow, dateHeaders, dateHeaderRow, editorHeader,
/// selectionHeader, sheetChrome, deleteDaySheet) against it, and the views read their sizes and
/// rules from here.
///
/// v0.6 places every header row with `fitRow`, from the pane width and the widths the views
/// measured for the row's elements, so a narrow pane, a longer translation and larger text are
/// one question: does what the row needs fit in what it has.
enum ScreenChrome {
    /// Space between the window (or pane) edge and the first or last header control.
    static let edgeInset: CGFloat = 16
    /// Round glass button in the editor (back, ⋯, ✓).
    static let buttonSize: CGFloat = 48
    /// Space between ⋯ and ✓ in the editor.
    static let editorActionGap: CGFloat = 8
    /// The least space between any two elements of a header row.
    static let rowGap: CGFloat = 8
    /// A pane at least this wide lets its bars' text grow with the text size, up to the limit.
    static let barTextMinPaneWidth: CGFloat = 480
    /// The most a bar's text grows (Android font scale; on iOS the xxxLarge step stands for it).
    static let textScaleLimit: CGFloat = 1.3

    /// How much the text of a bar grows (v0.6 `barTextScale`): not at all in a pane narrower than
    /// `barTextMinPaneWidth`, otherwise with the system text scale up to `textScaleLimit`, and never
    /// below the design size.
    static func barTextScale(paneWidth: CGFloat, textScale: CGFloat) -> CGFloat {
        guard barTextGrows(paneWidth: paneWidth) else { return 1 }
        return max(1, min(textScale, textScaleLimit))
    }

    static func barTextGrows(paneWidth: CGFloat) -> Bool { paneWidth >= barTextMinPaneWidth }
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

    // MARK: Header rows

    /// Where `fitRow` put the centre element.
    struct RowCentre: Equatable {
        var x: CGFloat
        var width: CGFloat
        /// 1, or 2 when it did not fit between its neighbours.
        var row: Int
        /// 1 centred, 2 moved to clear a neighbour, 3 narrowed, 4 on the second row.
        var step: Int
    }

    struct Row: Equatable {
        var rows: Int
        /// Leading edges of the leading and the trailing elements, in reading order.
        var leading: [CGFloat]
        var trailing: [CGFloat]
        /// 2 when the trailing elements had to leave the first row (rows without a centre element).
        var trailingRow: Int
        var centre: RowCentre?
    }

    /// Places the elements of one header row. `leading` and `trailing` are measured widths of the
    /// elements held against each edge; `centre` is the one element that wants the middle of the
    /// pane, with the width it wants and the narrowest it can be without clipping.
    ///
    /// The first of these that fits is used, and neighbours always stay `gap` apart: centred at the
    /// ideal width; the same width moved just far enough to clear its neighbours; narrowed down to
    /// `min`; on a second row in the middle. With no centre, the trailing elements move to a
    /// second row when they would come within `gap` of the leading ones.
    static func fitRow(width: CGFloat, leading: [CGFloat] = [], trailing: [CGFloat] = [],
                       centre: (ideal: CGFloat, min: CGFloat)? = nil,
                       edge: CGFloat = edgeInset, gap: CGFloat = rowGap) -> Row {
        var leadingX: [CGFloat] = []
        var cursor = edge
        for w in leading { leadingX.append(cursor); cursor += w + gap }
        let leadingEnd = leading.isEmpty ? edge : cursor - gap

        var trailingX = [CGFloat](repeating: 0, count: trailing.count)
        cursor = width - edge
        for i in trailing.indices.reversed() { cursor -= trailing[i]; trailingX[i] = cursor; cursor -= gap }
        let trailingStart = trailing.isEmpty ? width - edge : cursor + gap

        guard let centre else {
            let apart = leading.isEmpty || trailing.isEmpty || trailingStart - leadingEnd >= gap
            return Row(rows: apart ? 1 : 2, leading: leadingX, trailing: trailingX, trailingRow: apart ? 1 : 2, centre: nil)
        }

        let from = leading.isEmpty ? edge : leadingEnd + gap
        let to = trailing.isEmpty ? width - edge : trailingStart - gap
        let room = to - from
        let middle = width / 2 - centre.ideal / 2
        let placed: RowCentre
        if room >= centre.ideal {
            let x = max(from, min(middle, to - centre.ideal))
            placed = RowCentre(x: x, width: centre.ideal, row: 1, step: x == middle ? 1 : 2)
        } else if room >= centre.min {
            placed = RowCentre(x: from, width: room, row: 1, step: 3)
        } else {
            let w = min(centre.ideal, width - 2 * edge)
            placed = RowCentre(x: width / 2 - w / 2, width: w, row: 2, step: 4)
        }
        return Row(rows: placed.row, leading: leadingX, trailing: trailingX, trailingRow: 1, centre: placed)
    }

    // MARK: Editor top bar

    struct EditorHeader: Equatable {
        /// Leading edge of the date capsule.
        var dateCapsuleX: CGFloat
        /// 150 or what larger text asked for; less when it was narrowed to fit between back and ⋯ / ✓.
        var dateCapsuleWidth: CGFloat
        /// 1, or 2 when the capsule sits under the buttons.
        var dateCapsuleRow: Int
        /// Whether the capsule had to leave the centre to clear ⋯ / ✓ or back.
        var shifted: Bool
        /// Whether it is narrower than it asked to be.
        var narrowed: Bool
        /// Leading edges of ⋯ (nil when nothing can be selected) and ✓.
        var more: CGFloat?
        var check: CGFloat
        var dateCapsuleCenterX: CGFloat { dateCapsuleX + dateCapsuleWidth / 2 }
    }

    /// Back, the date capsule, then ⋯ and ✓ 8 apart. The capsule is the centre element of `fitRow`:
    /// in the middle of the pane, moved toward the leading side when ⋯ or ✓ would come within 8 of
    /// it, narrowed down to the width its date needs, and under the buttons when even that does
    /// not fit.
    ///
    /// `capsuleWidth` is the width the capsule wants (150, or more with larger text) and
    /// `capsuleMinWidth` the measured width of its date plus 8 on each side (the capsule gives up
    /// its padding and then the ⌄ on the way down).
    static func editorHeader(width: CGFloat, hasSelectableItems: Bool, capsuleWidth: CGFloat = dateCapsuleWidth,
                             capsuleMinWidth: CGFloat? = nil) -> EditorHeader {
        let row = fitRow(width: width, leading: [buttonSize],
                         trailing: hasSelectableItems ? [buttonSize, buttonSize] : [buttonSize],
                         centre: (ideal: capsuleWidth, min: min(capsuleMinWidth ?? capsuleWidth, capsuleWidth)),
                         gap: editorActionGap)
        let capsule = row.centre!
        return EditorHeader(dateCapsuleX: capsule.x, dateCapsuleWidth: capsule.width, dateCapsuleRow: capsule.row,
                            shifted: capsule.step == 2, narrowed: capsule.step == 3,
                            more: hasSelectableItems ? row.trailing[0] : nil, check: row.trailing[row.trailing.count - 1])
    }

    // MARK: Date header row

    struct DateHeaderRow: Equatable {
        var rows: Int
        /// Leading edge of the back capsule; nil when the view has none (연간).
        var backX: CGFloat?
        var toolsX: CGFloat
        /// What the tools capsule takes: its measured width, or less when its tools stand closer.
        var toolsWidth: CGFloat
        /// 2 when the tools capsule moved under the back capsule.
        var toolsRow: Int
    }

    /// The one-column date header: the back capsule against the leading edge and the tools capsule
    /// against the trailing edge, both at their measured widths. When they would come within 8 of
    /// each other the tools stand closer, down to `toolsMinWidth`; when even that does not fit the
    /// tools capsule moves to a second row, still against the trailing edge.
    static func dateHeaderRow(width: CGFloat, backWidth: CGFloat, toolsWidth: CGFloat, toolsMinWidth: CGFloat? = nil) -> DateHeaderRow {
        let row = fitRow(width: width, leading: backWidth > 0 ? [backWidth] : [], trailing: [toolsWidth])
        let backX: CGFloat? = backWidth > 0 ? row.leading[0] : nil
        if row.rows == 1 {
            return DateHeaderRow(rows: 1, backX: backX, toolsX: row.trailing[0], toolsWidth: toolsWidth, toolsRow: 1)
        }
        let from = edgeInset + backWidth + rowGap
        let room = width - edgeInset - from
        if room >= toolsMinWidth ?? toolsWidth {
            return DateHeaderRow(rows: 1, backX: backX, toolsX: from, toolsWidth: room, toolsRow: 1)
        }
        return DateHeaderRow(rows: 2, backX: backX, toolsX: row.trailing[0], toolsWidth: toolsWidth, toolsRow: 2)
    }

    // MARK: Editor selection header

    struct SelectionHeader: Equatable {
        var rows: Int
        var cancelX: CGFloat
        var deleteX: CGFloat
        var countX: CGFloat
        var countWidth: CGFloat
        /// 2 when the count did not fit between 취소 and 삭제.
        var countRow: Int
    }

    /// 취소 against the leading edge, 삭제 against the trailing edge and the count between them,
    /// all at measured widths. The count has no narrower form, so it moves to a second row when it
    /// does not fit between the buttons with 8 on each side.
    static func selectionHeader(width: CGFloat, cancelWidth: CGFloat, countWidth: CGFloat, deleteWidth: CGFloat) -> SelectionHeader {
        let row = fitRow(width: width, leading: [cancelWidth], trailing: [deleteWidth], centre: (ideal: countWidth, min: countWidth))
        let count = row.centre!
        return SelectionHeader(rows: row.rows, cancelX: row.leading[0], deleteX: row.trailing[0],
                               countX: count.x, countWidth: count.width, countRow: count.row)
    }

    // MARK: Sheets

    enum Sheet { case settings, tourGuideClose, startOwnRecords }
    enum Dismiss: String { case handle, scrimTap, swipeDown, systemBack }
    enum Action: String { case themeDots, start }

    struct SheetRules: Equatable {
        var closeButton: Bool
        var handle: Bool
        var dismiss: [Dismiss]
        var actions: [Action] = []
        var canDismiss: Bool { !dismiss.isEmpty }
    }

    /// No sheet has a × any more. Settings and the tour's guide sheet close by the handle, the scrim,
    /// a swipe or system back; '내 기록 시작' holds the theme dots and 시작 (UX v0.11) and cannot be
    /// dismissed.
    static func sheet(_ sheet: Sheet) -> SheetRules {
        switch sheet {
        case .settings, .tourGuideClose:
            SheetRules(closeButton: false, handle: true, dismiss: [.handle, .scrimTap, .swipeDown, .systemBack])
        case .startOwnRecords:
            SheetRules(closeButton: false, handle: false, dismiss: [], actions: [.themeDots, .start])
        }
    }
}

import SwiftUI

/// Lays a header row out by `ScreenChrome.fitRow` (UX v0.6 §2): the pane's width and the widths the
/// subviews measure at the current text size and language decide where everything goes, so a
/// narrow pane, a longer translation and larger text are handled by one rule.
///
/// Mark each subview with `.headerRow(.leading)`, `.headerRow(.trailing)` or `.headerRow(.centre)`
/// (at most one centre). Leading and trailing subviews keep their measured width. The centre takes
/// `centreIdeal` (or its measured width when that is wider or none is given), is narrowed down to
/// its measured width when its neighbours leave less, and moves to a second row when even that
/// does not fit. Without a centre the trailing subviews move to a second row when they would come
/// within `gap` of the leading ones.
struct HeaderRow: Layout {
    enum Role { case leading, centre, trailing }

    var edge: CGFloat = ScreenChrome.edgeInset
    var gap: CGFloat = ScreenChrome.rowGap
    /// Space between the first and the second row.
    var rowSpacing: CGFloat = 8
    /// The width the centre subview wants; its measured width when nil or narrower than that.
    var centreIdeal: CGFloat?
    /// The narrowest the centre subview may get; its measured width when nil.
    var centreMin: CGFloat?
    /// The single trailing subview may be narrowed down to the width it reports for a zero-width
    /// proposal before it moves to a second row (the date header's tools, UX v0.6 §4).
    var trailingNarrows = false

    struct Plan {
        var frames: [CGRect]
        var size: CGSize
        var rows: Int
    }

    func plan(width: CGFloat, subviews: Subviews) -> Plan {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let roles = subviews.map { $0[HeaderRowRoleKey.self] }
        let leading = subviews.indices.filter { roles[$0] == .leading }
        let trailing = subviews.indices.filter { roles[$0] == .trailing }
        let centre = subviews.indices.first { roles[$0] == .centre }

        let measured = centre.map { sizes[$0].width }
        var rowOf = [Int](repeating: 1, count: subviews.count)
        var xs = [CGFloat](repeating: 0, count: subviews.count)
        var widths = sizes.map(\.width)

        if trailingNarrows, centre == nil, leading.count <= 1, trailing.count == 1 {
            let tools = trailing[0]
            let narrowest = subviews[tools].sizeThatFits(ProposedViewSize(width: 0, height: nil)).width
            let rule = ScreenChrome.dateHeaderRow(width: width, backWidth: leading.first.map { sizes[$0].width } ?? 0,
                                                  toolsWidth: sizes[tools].width, toolsMinWidth: min(narrowest, sizes[tools].width))
            if let back = leading.first { xs[back] = rule.backX ?? edge }
            xs[tools] = rule.toolsX
            widths[tools] = rule.toolsWidth
            rowOf[tools] = rule.toolsRow
            return finish(rows: rule.rows, width: width, subviews: subviews, sizes: sizes, xs: xs, widths: widths, rowOf: rowOf)
        }

        let row = ScreenChrome.fitRow(
            width: width, leading: leading.map { sizes[$0].width }, trailing: trailing.map { sizes[$0].width },
            centre: measured.map { natural in
                let narrowest = min(centreMin ?? natural, natural)
                return (ideal: max(centreIdeal ?? natural, natural), min: narrowest)
            }, edge: edge, gap: gap)

        for (i, index) in leading.enumerated() { xs[index] = row.leading[i] }
        for (i, index) in trailing.enumerated() { xs[index] = row.trailing[i]; rowOf[index] = row.trailingRow }
        if let centre, let placed = row.centre {
            xs[centre] = placed.x
            widths[centre] = placed.width
            rowOf[centre] = placed.row
        }
        return finish(rows: row.rows, width: width, subviews: subviews, sizes: sizes, xs: xs, widths: widths, rowOf: rowOf)
    }

    private func finish(rows: Int, width: CGFloat, subviews: Subviews, sizes: [CGSize], xs: [CGFloat], widths: [CGFloat], rowOf: [Int]) -> Plan {
        func height(of line: Int) -> CGFloat {
            subviews.indices.filter { rowOf[$0] == line }.map { sizes[$0].height }.max() ?? 0
        }
        let first = height(of: 1)
        let second = rows == 2 ? height(of: 2) : 0
        let secondTop = first > 0 ? first + rowSpacing : 0
        let frames = subviews.indices.map { index -> CGRect in
            let lineHeight = rowOf[index] == 1 ? first : second
            let top = rowOf[index] == 1 ? 0 : secondTop
            return CGRect(x: xs[index], y: top + (lineHeight - sizes[index].height) / 2, width: widths[index], height: sizes[index].height)
        }
        return Plan(frames: frames, size: CGSize(width: width, height: rows == 2 ? secondTop + second : first), rows: rows)
    }

    /// The width the row takes when nothing is proposed: everything side by side.
    private func naturalWidth(_ subviews: Subviews) -> CGFloat {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        return 2 * edge + widths.reduce(0, +) + gap * CGFloat(max(0, widths.count - 1))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.map { $0.isFinite ? $0 : naturalWidth(subviews) } ?? naturalWidth(subviews)
        return plan(width: width, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = plan(width: bounds.width, subviews: subviews)
        for (index, frame) in plan.frames.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                                  proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

private struct HeaderRowRoleKey: LayoutValueKey {
    static let defaultValue: HeaderRow.Role = .leading
}

extension View {
    /// Where this view sits in a `HeaderRow`.
    func headerRow(_ role: HeaderRow.Role) -> some View { layoutValue(key: HeaderRowRoleKey.self, value: role) }
}

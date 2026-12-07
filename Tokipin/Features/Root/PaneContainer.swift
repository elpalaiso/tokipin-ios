import SwiftUI

/// UX v0.4 window container. Reads the app window's size (the keyboard never shrinks it), decides
/// one column or two panes with `Adaptive.layout`, and draws the same state either way: one column
/// is the v0.3 screen; two panes put the calendar (or the search list) on the left and the day on
/// the right.
///
/// What must outlast a layout change stays at the same place in the tree:
/// - the first explore screen is the one column and, in two panes, the calendar pane (only its
///   role changes), so its scroll positions, search field, sheets and dialogs stay;
/// - the editor is a layer here, not a full-screen cover, so only its frame moves.
///
/// Folds are read from iOS 27.1 on (division reserved regions); below that a window has none.
struct PaneContainer: View {
    @Environment(RecordStore.self) private var store
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let editorAllowsKeyboard: Bool
    @State private var window: CGSize = .zero
    /// The window's own safe area (status bar, home indicator, rounded corners), without the keyboard.
    @State private var insets = EdgeInsets()
    /// The same with the keyboard: its bottom is how far the keyboard reaches up from the window's bottom.
    @State private var keyboardInsets = EdgeInsets()
    /// The window's safe area as it was with no editor open. A half-open iPhone Duo with the keyboard
    /// docked on the lower half reports that whole half as unsafe (not as keyboard), so the dimmed
    /// calendar pane under the editor keeps these instead.
    @State private var restingInsets = EdgeInsets()
    /// The least height the search list needs above the keyboard: its field (64) and one result row.
    private static let searchListMinHeight: CGFloat = 120

    var body: some View {
        // The size comes from a GeometryReader that ignores every safe area, the keyboard included:
        // the decision and the panes' frames never follow the keyboard (§1), and a GeometryReader never
        // grows with its content (rotation). Each pane then takes the safe area and keyboard that
        // overlap its own frame.
        GeometryReader { proxy in
            panesView(window: proxy.size, fold: Self.fold(in: proxy))
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .onChange(of: proxy.size, initial: true) { _, size in window = size }
        }
        .ignoresSafeArea()
        .background {
            Color.clear.ignoresSafeArea(.keyboard)
                .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: {
                    insets = $0
                    if app.editorDay == nil { restingInsets = $0 }
                }
        }
        .background {
            Color.clear.onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { keyboardInsets = $0 }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: app.editorDay)
    }

    @ViewBuilder
    private func panesView(window: CGSize, fold: Adaptive.Fold?) -> some View {
        let layout = Adaptive.layout(width: window.width, height: window.height, fold: fold, journalEmpty: store.isEmpty)
        let panes = window != .zero && layout.isTwoPane
        let whole = CGRect(origin: .zero, size: window)
        let (calendar, day): (CGRect, CGRect) = switch layout {
        case .sideBySide(let c, let d), .stacked(let d, let c): panes ? (c, d) : (whole, whole)
        // One column beside a separating fold stays on its side of it; with no fold it is the window.
        case .single(let content): fold?.separating == true ? (content, content) : (whole, whole)
        }
        let editing = app.editorDay != nil
        // One column on its side of a fold: the window's backdrop shows through, as in the panes, so
        // no edge of a second backdrop is drawn beside the hinge.
        let foldSide = window != .zero && !panes && fold?.separating == true
        // Half-open with a horizontal fold, the keyboard docks on the whole lower half, over the
        // calendar pane. While search has the keyboard there, the search list moves up into the day
        // pane's place (same instance, only its frame moves) and the day pane steps aside; once the
        // keyboard goes down (a result opened, or the field left), each pane is back in its place.
        // The list is also there while an opened result is highlighted, and its field can take the
        // keyboard again. It moves when the keyboard leaves it less than a header and a row, not only
        // when the keyboard reaches the fold exactly.
        let searchMovesUp: Bool = {
            guard case .stacked = layout, panes, !editing, app.isSearching || app.searchHighlight != nil else { return false }
            let keyboardTop = window.height - max(insets.bottom, keyboardInsets.bottom)
            return keyboardTop - calendar.minY < Self.searchListMinHeight
        }()
        let calendarFrame = searchMovesUp ? day : calendar
        ZStack(alignment: .topLeading) {
            BrandBackground()
            // One column, or the calendar pane: the same instance either way.
            ExploreView(role: panes ? .calendar : .single)
                // Bars keep their frame in a narrow pane and grow where it has room (v0.6 §1).
                .environment(\.barTextScaling, BrandFont.barScaling(paneWidth: calendarFrame.width))
                .environment(\.drawsOwnBackground, !panes && !foldSide)
                // The empty home's rabbit keeps the window's bottom-trailing corner, past the hinge if need be.
                .environment(\.windowCornerShift, foldSide ? CGSize(width: window.width - calendar.maxX, height: window.height - calendar.maxY) : .zero)
                // Beside a fold the editor has no backdrop either: hide the column it covers.
                .opacity(foldSide && editing ? 0 : 1)
                // While the editor is open the keyboard is the editor's: it covers the dimmed calendar
                // pane (below a tabletop fold, or beside the editor) without pushing its content up.
                .safeAreaPadding(panes && editing ? paneInsets(calendarFrame, window: restingInsets) : paneInsets(calendarFrame))
                .frame(width: calendarFrame.width, height: calendarFrame.height)
                // Moved up, the search list ends at the fold: its rows do not run on across the hinge
                // to the keyboard.
                .clipShape(Rectangle().inset(by: searchMovesUp ? 0 : -4000))
                // Two panes, editing: the calendar is dimmed and out of reach of touch and VoiceOver.
                .overlay { if panes && editing { Color.black.opacity(0.45).accessibilityHidden(true) } }
                .allowsHitTesting(!editing)
                .accessibilityHidden(editing)
                .accessibilityElement(children: .contain)
                .offset(x: calendarFrame.minX, y: calendarFrame.minY)
            if panes {
                ExploreView(role: .day)
                    .environment(\.barTextScaling, BrandFont.barScaling(paneWidth: day.width))
                    .safeAreaPadding(paneInsets(day))
                    .frame(width: day.width, height: day.height)
                    // The editor (or the search list moved up) takes this place without its own
                    // backdrop: hide what it covers.
                    .opacity(editing || searchMovesUp ? 0 : 1)
                    .allowsHitTesting(!searchMovesUp)
                    .accessibilityHidden(editing || searchMovesUp)
                    .accessibilityElement(children: .contain)
                    .offset(x: day.minX, y: day.minY)
                if case .stacked = layout {
                    Rectangle().fill(Palette.lineDivider)
                        .frame(width: day.width, height: 1)
                        .offset(x: day.minX, y: (day.maxY + calendar.minY) / 2)
                        .accessibilityHidden(true)
                } else {
                    Rectangle().fill(Palette.lineDivider)
                        .frame(width: 1, height: window.height)
                        .offset(x: (calendar.maxX + day.minX) / 2)
                        .accessibilityHidden(true)
                }
            }
            // Same place in the tree in every layout, so the editor is never rebuilt.
            if let editorDay = app.editorDay, app.editorIsStory {
                StoryEditorView(day: editorDay)
                    .id("story" + editorDay.string)
                    .environment(\.barTextScaling, BrandFont.barScaling(paneWidth: day.width))
                    .environment(\.drawsOwnBackground, !panes && !foldSide)
                    .safeAreaPadding(paneInsets(day))
                    .frame(width: day.width, height: day.height)
                    .offset(x: day.minX, y: day.minY)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
            } else if let editorDay = app.editorDay {
                EditorView(day: editorDay, focusItem: app.editorFocusItem, startsWithKeyboard: app.editorStartsWithKeyboard,
                           allowsKeyboard: editorAllowsKeyboard, store: store)
                    .id(editorDay)
                    .environment(\.barTextScaling, BrandFont.barScaling(paneWidth: day.width))
                    .environment(\.drawsOwnBackground, !panes && !foldSide)
                    .safeAreaPadding(paneInsets(day))
                    .frame(width: day.width, height: day.height)
                    .offset(x: day.minX, y: day.minY)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
            }
        }
        .onChange(of: panes, initial: true) { _, two in app.twoPane = two }
    }

    /// The active division region (a half-open iPhone Duo's hinge, or the gap between two physical
    /// screens) in the window's coordinates. The proxy ignores every safe area, so its space is the
    /// window's. Before iOS 27.1 there is none; a flat fold reports no active region.
    private static func fold(in proxy: GeometryProxy) -> Adaptive.Fold? {
        if #available(iOS 27.1, *) {
            let window = CGRect(origin: .zero, size: proxy.size)
            let regions = proxy.reservedRegions(kind: .division)
                .map(\.frame).map { $0.intersection(window) }.filter { !$0.isNull && !$0.isEmpty }
            // The widest region wins if a window ever reports more than one.
            if let frame = regions.max(by: { max($0.width, $0.height) < max($1.width, $1.height) }) {
                return Adaptive.Fold(divisionFrame: frame)
            }
        }
        return nil
    }

    /// The window's safe area and keyboard that overlap a pane: a lower pane starts at its header; a
    /// pane the keyboard does not reach keeps its bottom.
    /// With `window` given, only that safe area counts and the keyboard is left out.
    private func paneInsets(_ frame: CGRect, window windowInsets: EdgeInsets? = nil) -> EdgeInsets {
        let insets = windowInsets ?? self.insets
        let bottomEdge = window.height - (windowInsets == nil ? max(insets.bottom, keyboardInsets.bottom) : insets.bottom)
        return EdgeInsets(top: max(insets.top - frame.minY, 0),
                          leading: max(insets.leading - frame.minX, 0),
                          bottom: max(frame.maxY - bottomEdge, 0),
                          trailing: max(frame.maxX - (window.width - insets.trailing), 0))
    }
}

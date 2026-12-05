import SwiftUI

extension EnvironmentValues {
    /// Inside a row that scrolls sideways (the month rail): text there may run past the window's
    /// edges on purpose, so the layout audit does not count that as leaving the screen.
    @Entry var scrollsSideways: Bool = false
    /// A bar that floats over scrolling content (the bottom buttons): content passing under it is
    /// meant to, so the layout audit does not count that as overlap.
    @Entry var floatsOverContent: Bool = false
    /// Window rect of the nearest `List`, which cuts off its rows like a scroll view does; rows do
    /// not see a SwiftUI scroll view's bounds.
    @Entry var layoutAuditClip: CGRect?
}

extension View {
    /// Marks a `List` whose rows the layout audit should only count where the list shows them.
    @ViewBuilder func clipsLayoutAudit() -> some View {
        #if DEBUG
        if LayoutAudit.isRecording { modifier(LayoutAuditClip()) } else { self }
        #else
        self
        #endif
    }
}

#if DEBUG
/// Test-only record of where every piece of brand text sits on screen, for the automatic screen
/// checks (tokipin `native-spec/proposals/responsive-layout.md`, stage 2). `brandFont(...)` adds a
/// probe while `isRecording` is on; nothing is measured in normal runs.
@MainActor
enum LayoutAudit {
    static var isRecording = false

    struct Entry {
        /// `File.swift:line` of the `brandFont(...)` call.
        var source: String
        /// In window coordinates.
        var frame: CGRect = .zero
        /// Height the text wants at its own width (its lines, without truncation).
        var wrappedHeight: CGFloat = 0
        /// Size of the text on one unbroken line.
        var singleLine: CGSize = .zero
        /// The text's `minimumScaleFactor`: it may shrink this far to fit one line before it is cut.
        var minimumScale: CGFloat = 1
        /// In a layer that is not shown (ExploreView keeps its other levels alive at opacity 0).
        var hidden = false
        var sideways = false
        var floating = false
        /// The part of the nearest scroll view's bounds, in window coordinates; text outside it is cut
        /// off by the scroll view, not shown.
        var scrollBounds: CGRect?
        /// The frame as far as it is shown.
        var clip: CGRect?
        var visible: CGRect {
            let scrolled = scrollBounds.map { frame.intersection($0) } ?? frame
            return clip.map { scrolled.intersection($0) } ?? scrolled
        }
    }

    private(set) static var entries: [UUID: Entry] = [:]

    static func update(_ id: UUID, _ change: (inout Entry) -> Void, source: String) {
        var entry = entries[id] ?? Entry(source: source)
        change(&entry)
        entries[id] = entry
    }

    static func remove(_ id: UUID) { entries[id] = nil }
    static func reset() { entries = [:] }

    struct Problem: CustomStringConvertible {
        var kind: String
        var sources: [String]
        var detail: String
        var description: String { "\(kind) \(sources.joined(separator: " × ")) \(detail)" }
    }

    /// Overlap, truncation and text leaving the window among the shown entries inside `bounds`.
    static func problems(in bounds: CGRect) -> [Problem] {
        let shown = entries.values.filter { entry in
            let visible = entry.visible
            return !entry.hidden && !visible.isNull && visible.width > 0.5 && visible.height > 0.5 && visible.intersects(bounds)
        }
        var found: [Problem] = []
        func describe(_ rect: CGRect) -> String {
            String(format: "(%.0f,%.0f %.0f×%.0f)", rect.minX, rect.minY, rect.width, rect.height)
        }
        for entry in shown {
            let frame = entry.frame
            if entry.wrappedHeight > frame.height + 1 {
                found.append(Problem(kind: "clipped", sources: [entry.source],
                                     detail: "needs height \(Int(entry.wrappedHeight.rounded())) at \(describe(frame))"))
            } else if abs(entry.singleLine.height - frame.height) <= 1, entry.singleLine.width * entry.minimumScale > frame.width + 1 {
                found.append(Problem(kind: "truncated", sources: [entry.source],
                                     detail: "needs width \(Int(entry.singleLine.width.rounded())) at \(describe(frame))"))
            }
            if !entry.sideways, frame.minX < bounds.minX - 0.5 || frame.maxX > bounds.maxX + 0.5 {
                found.append(Problem(kind: "off-screen", sources: [entry.source], detail: describe(frame)))
            }
        }
        let sorted = shown.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
        for (index, a) in sorted.enumerated() {
            for b in sorted[(index + 1)...] where !a.floating && !b.floating {
                let overlap = a.visible.intersection(b.visible)
                guard !overlap.isNull, overlap.width > 1, overlap.height > 1 else { continue }
                found.append(Problem(kind: "overlap", sources: [a.source, b.source],
                                     detail: "\(describe(a.frame)) \(describe(b.frame))"))
            }
        }
        return found
    }
}

private struct LayoutAuditClip: ViewModifier {
    @State private var frame: CGRect?
    func body(content: Content) -> some View {
        content
            .environment(\.layoutAuditClip, frame)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
    }
}

private struct Placement: Equatable {
    var frame: CGRect
    var scroll: CGRect?
}

/// Reports a text's frame and the sizes it would like, so a test can find overlap and truncation.
struct LayoutProbe: ViewModifier {
    let source: String
    @State private var id = UUID()
    @Environment(\.layerHidden) private var hidden
    @Environment(\.scrollsSideways) private var sideways
    @Environment(\.floatsOverContent) private var floating
    @Environment(\.layoutAuditClip) private var clip
    @Environment(\.minimumScaleFactor) private var minimumScale

    func body(content: Content) -> some View {
        content
            .background {
                content.fixedSize(horizontal: false, vertical: true).hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        LayoutAudit.update(id, { $0.wrappedHeight = height }, source: source)
                    }
                    .accessibilityHidden(true)
            }
            .background {
                content.fixedSize().hidden()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                        LayoutAudit.update(id, { $0.singleLine = size }, source: source)
                    }
                    .accessibilityHidden(true)
            }
            .onGeometryChange(for: Placement.self) { proxy in
                let frame = proxy.frame(in: .global)
                return Placement(frame: frame, scroll: proxy.bounds(of: .scrollView).map { $0.offsetBy(dx: frame.minX, dy: frame.minY) })
            } action: { placement in
                LayoutAudit.update(id, {
                    $0.frame = placement.frame
                    $0.scrollBounds = placement.scroll
                    $0.hidden = hidden
                    $0.sideways = sideways
                    $0.floating = floating
                    $0.clip = clip
                    $0.minimumScale = minimumScale
                }, source: source)
            }
            .onChange(of: hidden) { _, value in LayoutAudit.update(id, { $0.hidden = value }, source: source) }
            .onChange(of: clip, initial: true) { _, value in LayoutAudit.update(id, { $0.clip = value }, source: source) }
            .onDisappear { LayoutAudit.remove(id) }
    }
}
#endif

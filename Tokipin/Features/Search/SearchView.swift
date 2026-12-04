import SwiftUI

/// Search words, emoji, places, times and dates; results grouped by day, newest first.
struct SearchView: View {
    @Environment(\.drawsOwnBackground) private var drawsOwnBackground
    @Environment(RecordStore.self) private var store
    @Environment(AppModel.self) private var app
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var app = app
        ZStack {
            if drawsOwnBackground { BrandBackground() }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    CircleIconButton(accessibilityLabel: "검색 닫기", action: close) {
                        Image("IconBack").renderingMode(.template).resizable().scaledToFit()
                    }
                    // Esc closes search (UX v0.4 §6.3).
                    .keyboardShortcut(.escape, modifiers: [])
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15))
                            .foregroundStyle(Palette.textSecondary)
                        // Vertical so a larger text size wraps the prompt and the query instead of
                        // cutting them off (UX v0.6 stage 2); Return still only ends typing.
                        TextField("", text: Binding(get: { app.searchQuery }, set: { value in
                            if value.contains("\n") {
                                app.searchQuery = value.replacingOccurrences(of: "\n", with: "")
                                focused = false
                            } else {
                                app.searchQuery = value
                            }
                        }), prompt: Text("단어, 장소, 날짜 검색").foregroundStyle(Palette.textSecondary.opacity(0.7)), axis: .vertical)
                            .lineLimit(1...4)
                            .padding(.vertical, 8)
                            .brandFont(16)
                            .foregroundStyle(Palette.textPrimary)
                            .focused($focused)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        if !app.searchQuery.isEmpty {
                            Button { app.searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.textSecondary)
                                    .frame(width: 32, height: 44)
                            }
                            .accessibilityLabel("검색어 지우기")
                        }
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 6)
                    .frame(minHeight: 48)
                    .glassSurface(in: Capsule(), interactive: false)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                results
            }
        }
        .onAppear {
            if app.searchReturn == nil { app.searchReturn = (app.level, app.selectedDay) }
            if app.searchHighlight == nil { focused = true }
        }
    }

    @ViewBuilder
    private var results: some View {
        let found = store.search(app.searchQuery)
        if app.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty {
            Spacer()
        } else if found.isEmpty {
            Text("검색 결과가 없어요.")
                .brandFont(15)
                .foregroundStyle(Palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 24)
            Spacer()
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(found) { result in
                        Button { open(result) } label: { row(result) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func row(_ result: SearchResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(result.day.label)
                .brandFont(13, scaling: .full)
                .foregroundStyle(Palette.textSecondary)
            HStack(spacing: 10) {
                if let item = result.item {
                    KindIcon(kind: item.kind, size: 16)
                    Text(item.displayValue)
                        .brandFont(18, scaling: .full)
                        .foregroundStyle(Palette.textPrimary)
                } else {
                    // A story: no kind icon, one line around the match (UX v0.8 §6).
                    Text(verbatim: result.story ?? "")
                        .brandFont(16, scaling: .full)
                        .foregroundStyle(Palette.textPrimary.opacity(DayStory.storyOpacity))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.textSecondary)
            }
            Rectangle().fill(Palette.lineDivider).frame(height: 1)
        }
        .padding(.top, 18)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label(result))
    }

    private func label(_ result: SearchResult) -> String {
        if let item = result.item { return "\(result.day.label), \(item.kind.label) \(item.displayValue)" }
        return String(localized: "이야기, \(result.day.label), \(result.story ?? "")")
    }

    private func open(_ result: SearchResult) {
        focused = false
        app.searchHighlight = result.item?.id ?? DayStory.searchHighlightID
        app.openDay(result.day)
        app.requestReveal(result.day)
        app.isSearching = false
    }

    /// Closing search returns to the view and date that were open before it.
    private func close() {
        focused = false
        app.isSearching = false
        app.searchHighlight = nil
        app.searchQuery = ""
        if app.twoPane {
            // Two panes: the calendar pane goes back to its view and shows the selected date
            // (the result's date when one was opened); nothing else moves.
            app.searchReturn = nil
            app.requestReveal(app.selectedDay)
            return
        }
        if let (level, day) = app.searchReturn {
            app.navigate(to: day, level: level, haptic: false)
            app.requestReveal(day)
        }
        app.searchReturn = nil
    }
}

import SwiftUI

/// 이야기 쓰기 (UX v0.8 §3, Figma 694:7061 / 694:7225): ‹, the date (not a picker) and ✓ above one
/// multi-line text. Up to 1,000 characters, the count from 900; ✓ trims and saves (or deletes an
/// emptied story), ‹ keeps what was written as the day's story draft.
struct StoryEditorView: View {
    @Environment(\.drawsOwnBackground) private var drawsOwnBackground
    @Environment(\.barTextScaling) private var barScaling
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(RecordStore.self) private var store
    @Environment(AppModel.self) private var app

    let day: DayKey
    @State private var text = ""
    @State private var loaded = false
    @State private var saveFailed = false
    @FocusState private var focused: Bool

    private var saved: String? { store.story(on: day) }
    private var counter: DayStory.Counter { DayStory.counter(text) }
    private var blocked: Bool { DayStory.commit(text, saved: saved).action == .blocked }

    var body: some View {
        ZStack {
            if drawsOwnBackground { BrandBackground() }
            VStack(spacing: 0) {
                header
                editor
                footer
            }
            .contentColumn()
        }
        .onAppear(perform: load)
        .task(id: day) { await focusOnOpen() }
        .onChange(of: text) { old, new in
            let edit = DayStory.applyEdit(old: old, new: new)
            if edit.text != new { text = edit.text; return }
            guard loaded else { return }
            store.updateStoryDraft(DayStory.back(new, saved: saved), for: day)
            announceCounter(old: DayStory.counter(old), new: DayStory.counter(new))
        }
    }

    // MARK: Header

    private var header: some View {
        let date = DateHeader.editor(day)
        return HeaderRow(gap: ScreenChrome.editorActionGap,
                         centreIdeal: BrandFont.barValue(ScreenChrome.dateCapsuleWidth, scaling: barScaling, for: typeSize),
                         centreMin: EditorDateCapsule.minWidth(for: date, scaling: barScaling)) {
            CircleIconButton(accessibilityLabel: "이야기 닫기, 초안 보관", size: ScreenChrome.buttonSize, action: close) {
                Image("IconBack").renderingMode(.template).resizable().scaledToFit()
            }
            .keyboardShortcut(.escape, modifiers: [])
            .accessibilitySortPriority(3)
            .headerRow(.leading)
            CircleIconButton(accessibilityLabel: "이야기 저장", size: ScreenChrome.buttonSize, action: finish) {
                Image("IconCheck").renderingMode(.template).resizable().scaledToFit()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(blocked)
            .opacity(blocked ? 0.45 : 1)
            .accessibilitySortPriority(1)
            .headerRow(.trailing)
            // The date only shows the day: no ⌄, nothing to pick (§3).
            EditorDateCapsule(date: date, picker: false)
                .foregroundStyle(Palette.textPrimary)
                .glassSurface(in: Capsule())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: day.spokenLabel))
                .accessibilityShowsLargeContentViewer { Text(verbatim: date) }
                .accessibilitySortPriority(2)
                .headerRow(.centre)
        }
        .padding(.vertical, 7)
        .frame(minHeight: 62)
    }

    // MARK: Text

    private var editor: some View {
        let font = BrandFont.uiFont(DayStory.textSize, scaling: .full,
                                    compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize)))
        let spacing = max(0, DayStory.lineHeight * font.pointSize / DayStory.textSize - font.lineHeight)
        return ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("이날의 이야기")
                    .brandFont(DayStory.textSize, scaling: .full)
                    .foregroundStyle(Palette.textPrimary.opacity(DayStory.promptOpacity))
                    .padding(.top, 8)
                    .padding(.leading, 5)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .brandFont(DayStory.textSize, scaling: .full)
                .lineSpacing(spacing)
                .foregroundStyle(Palette.textPrimary)
                .tint(Palette.accentFill)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .accessibilityLabel(Text("이야기"))
                .accessibilityIdentifier("story.text")
        }
        .padding(.horizontal, 21)
        .padding(.top, 18)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var footer: some View {
        if saveFailed {
            Text("저장하지 못했어요. 저장 공간을 확인해 주세요.")
                .brandFont(13, scaling: .full)
                .foregroundStyle(Palette.accentFill)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 26)
                .padding(.bottom, 8)
        }
        if counter.visible {
            // "962 / 1,000" in the app's number format, against the trailing edge above the keyboard.
            Text(verbatim: "\(counter.count.formatted()) / \(DayStory.maxLength.formatted())")
                .brandFont(13, scaling: .full)
                .monospacedDigit()
                .foregroundStyle(counter.over ? Palette.accentFill : Palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .accessibilityLabel(Text("\(counter.count)자, 최대 \(DayStory.maxLength)자"))
        }
    }

    // MARK: Actions

    private func load() {
        text = store.storyDraft(for: day) ?? saved ?? ""
        // Set after the first change has gone by, so opening writes no draft.
        DispatchQueue.main.async { loaded = true }
    }

    /// Opens with the keyboard up, as the record editor and Android do (spec: "focused on open").
    /// Focus asked for while the screen is still sliding in is dropped, so ask again until the
    /// field holds it; once it does, or the screen goes away, stop.
    private func focusOnOpen() async {
        for wait in [0, 120, 250, 450, 800] {
            if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
            if Task.isCancelled || focused { return }
            focused = true
            await Task.yield()
        }
    }

    private func announceCounter(old: DayStory.Counter, new: DayStory.Counter) {
        if new.atLimit && !old.atLimit || new.visible && !old.visible {
            AccessibilityNotification.Announcement(String(localized: "\(new.count)자, 최대 \(DayStory.maxLength)자")).post()
        }
    }

    private func finish() {
        let commit = DayStory.commit(text, saved: saved)
        switch commit.action {
        case .blocked:
            return
        case .save, .delete:
            do {
                try store.saveStory(commit.story, for: day)
            } catch {
                saveFailed = true
                return
            }
        case .unchanged:
            break
        }
        store.updateStoryDraft(nil, for: day)
        leave()
    }

    private func close() {
        store.updateStoryDraft(DayStory.back(text, saved: saved), for: day)
        leave()
    }

    private func leave() {
        focused = false
        app.editorDay = nil
        app.editorIsStory = false
    }
}

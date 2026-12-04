import SwiftUI
import UniformTypeIdentifiers

struct SettingsImportRow: View {
    @Environment(RecordStore.self) private var store
    @State private var choosingFile = false
    @State private var loading = false
    @State private var preview: Preview?
    @State private var notice: String?

    private struct Preview {
        let file: RecordImport
        let counts: RecordImportSummary

        var message: String {
            var lines = [counts.addsSomething ? String(localized: "기존 기록을 유지하고 새 조각만 추가해요.") : String(localized: "새로 가져올 조각이 없어요."),
                         String(localized: "추가할 조각: \(counts.added)")]
            // UX v0.8 §7: shown only when stories come in.
            if counts.stories > 0 { lines.append(String(localized: "이야기 \(counts.stories)개")) }
            lines += [String(localized: "이미 있는 조각: \(counts.existing)"),
                      String(localized: "초안이 있어 건너뛴 조각: \(counts.draft)")]
            return lines.joined(separator: "\n")
        }
    }

    var body: some View {
        Button {
            notice = nil
            choosingFile = true
        } label: {
            HStack {
                Text("가져오기").brandFont(16, scaling: .full)
                Spacer()
                if loading {
                    ProgressView().accessibilityLabel("기록을 불러오는 중이에요.")
                } else {
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.textSecondary)
                }
            }
            .padding(.leading, 8).padding(.trailing, 3)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .accessibilityHint(Text("토키핀에서 내보낸 JSON 파일을 선택해요."))
        .accessibilityIdentifier("settings.import")
        .buttonStyle(.plain)
        .disabled(loading || store.state != .loaded)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError {
                    show(String(localized: "기록을 불러오지 못했어요"))
                }
            }
        }
        .alert("기록 가져오기", isPresented: Binding(get: { preview != nil }, set: { if !$0 { preview = nil } }), presenting: preview) { pending in
            if pending.counts.addsSomething {
                Button("취소", role: .cancel) {}
                Button("가져오기") { commit(pending.file) }
            } else {
                Button("확인", role: .cancel) {}
            }
        } message: { pending in
            Text(verbatim: pending.message)
        }
        if let notice {
            Text(verbatim: notice).brandFont(13, scaling: .full).foregroundStyle(Palette.accentFill)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 10)
        }
    }

    private func read(_ url: URL) {
        loading = true
        Task { @MainActor in
            defer { loading = false }
            do {
                let file = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    var coordinationError: NSError?
                    var read: Result<Data, Error>?
                    NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { local in
                        read = Result { try Data(contentsOf: local) }
                    }
                    if let coordinationError { throw coordinationError }
                    guard let read else { throw CocoaError(.fileReadUnknown) }
                    return try RecordImport(data: read.get())
                }.value
                preview = Preview(file: file, counts: try store.importRecords(file, commit: false))
            } catch {
                show(String(localized: "이 파일을 가져올 수 없어요. 토키핀에서 내보낸 JSON 파일을 선택해 주세요."))
            }
        }
    }

    private func commit(_ file: RecordImport) {
        do {
            let counts = try store.importRecords(file, commit: true)
            if counts.stories > 0 {
                show(String(localized: "가져온 조각: \(counts.added)") + "\n" + String(localized: "이야기 \(counts.stories)개"))
            } else {
                show(counts.added > 0 ? String(localized: "가져온 조각: \(counts.added)") : String(localized: "새로 가져올 조각이 없어요."))
            }
        } catch {
            show(String(localized: "저장하지 못했어요"))
        }
    }

    private func show(_ message: String) {
        notice = message
        AccessibilityNotification.Announcement(message).post()
    }
}

import SwiftUI
import UniformTypeIdentifiers

/// Journal preferences and local file transfers.
struct SettingsView: View {
    @Environment(RecordStore.self) private var store
    @Environment(UsageAnalytics.self) private var usage
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Haptics.enabledKey) private var hapticsEnabled = true
    @State private var exportDocument: RecordsDocument?
    @State private var exportMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                // Figma 536:3186: 설정, then three groups of plain rows
                // (사용 환경 · 기록 · 도움말 및 정보). No × (design review 2026-12-03):
                // the sheet closes by its handle, a scrim tap or a swipe down.
                VStack(alignment: .leading, spacing: 0) {
                    Text("설정").font(.brand(24, .semibold, scaling: .full)).accessibilityAddTraits(.isHeader)
                        .frame(minHeight: 44, alignment: .leading)
                        .padding(.top, 24)
                        .padding(.bottom, 10)

                    section("사용 환경") {
                        Toggle(isOn: $hapticsEnabled) { Text("진동").font(.brand(16, scaling: .full)) }
                            .tint(Palette.focus)
                            .padding(.leading, 8).padding(.trailing, 2)
                            .padding(.vertical, 8)
                            .frame(minHeight: 52)
                            .accessibilityHint(Text("날짜를 넘기거나 보기를 바꿀 때 가볍게 진동해요."))
                        divider
                        Toggle(isOn: Binding(get: { usage.isEnabled }, set: { usage.setEnabled($0) })) {
                            Text("앱 사용 통계 공유").font(.brand(16, scaling: .full))
                        }
                        .tint(Palette.focus)
                        .padding(.leading, 8).padding(.trailing, 2)
                        .disabled(!usage.isAvailable)
                        // A label that wraps (most languages) keeps clear of the lines; one line is still 52.
                        .padding(.vertical, 8)
                        .frame(minHeight: 52)
                        .accessibilityHint(Text("앱 실행과 저장 횟수 같은 사용 통계를 참고해 불편한 점을 살피고 기능을 개선해요. 작성한 기록 내용과 검색어는 보내지 않아요."))
                    }

                    section("기록") {
                        Button(action: export) { linkRow("내보내기") }
                            .buttonStyle(.plain)
                            .accessibilityHint(Text("저장한 기록을 JSON 파일로 내려받아요."))
                        if let exportMessage {
                            Text(exportMessage)
                                .font(.brand(13, scaling: .full))
                                .foregroundStyle(Palette.focus)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 8)
                                .padding(.bottom, 10)
                        }
                        if !store.isSample {
                            divider
                            SettingsImportRow()
                        }
                    }

                    section("도움말 및 정보") {
                        // Available with or without records; back returns to this sheet as it was.
                        NavigationLink { FeedbackView() } label: { linkRow("Tokipin에 한마디") }
                        divider
                        NavigationLink { PolicyView(document: .terms) } label: { linkRow("이용약관") }
                        divider
                        NavigationLink { PolicyView(document: .privacy) } label: { linkRow("개인정보 처리방침") }
                    }
#if DEBUG
                    DebugSampleSection()
#endif
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
            }
            .foregroundStyle(Palette.primary)
            .toolbar(.hidden, for: .navigationBar)
        }
        .fileExporter(
            isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
            document: exportDocument,
            contentType: .json,
            defaultFilename: "tokipin-\(DayKey.today.string)"
        ) { result in
            if case .success = result { exportMessage = String(localized: "기록을 내보냈어요.") }
        }
    }

    private func linkRow(_ title: LocalizedStringKey) -> some View {
        HStack {
            Text(title).font(.brand(16, scaling: .full))
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
        }
        .padding(.leading, 8).padding(.trailing, 3)
        .padding(.vertical, 8)
        .foregroundStyle(Palette.primary)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private var divider: some View { Rectangle().fill(Palette.line).frame(height: 1) }

    /// A small group title over a line, then its rows.
    private func section<Rows: View>(_ title: LocalizedStringKey, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.brand(13, .medium, scaling: .full))
                .foregroundStyle(Palette.secondary)
                .padding(.top, 15)
                .padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
            divider
            rows()
            divider
        }
        .padding(.horizontal, 4)
    }

    private func export() {
        do {
            exportDocument = RecordsDocument(data: try store.exportData())
            exportMessage = nil
        } catch {
            exportMessage = String(localized: "내보내지 못했어요. 다시 시도해 주세요.")
        }
    }
}

struct RecordsDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

#if DEBUG
/// Debug builds only: load the homepage's sample records (same generator as the web trial) or clear everything.
struct DebugSampleSection: View {
    @Environment(RecordStore.self) private var store
    @State private var message: String?
    @State private var confirmingRangeSamples = false
    @State private var replay: SampleTour?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "개발용 테스트 데이터")
                .font(.brand(15, .medium, scaling: .full))
                .padding(.top, 8)
            VStack(spacing: 0) {
                Button { replay = SampleTour() } label: {
                    Text("온보딩 다시 체험").font(.brand(16, .medium, scaling: .full))
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                        .contentShape(Rectangle())
                }
                Rectangle().fill(Palette.line).frame(height: 1)
                Button { load() } label: { row("예시 기록 넣기", detail: "기존 기록을 지우고 홈페이지 체험과 같은 3년치 기록을 넣어요.") }
                Rectangle().fill(Palette.line).frame(height: 1)
                Button { load(years: 10) } label: {
                    row("대용량 예시 넣기 (10년)", detail: "같은 생성 규칙으로 10년치를 넣어 속도를 확인해요. 기존 기록을 교체해요.")
                }
                Rectangle().fill(Palette.line).frame(height: 1)
                Button { confirmingRangeSamples = true } label: {
                    row("달력 범위 예시 넣기", detail: "2026.11.26 기준의 빈 달과 빈 해를 확인해요. 기존 기록과 초안을 교체해요.")
                }
                Rectangle().fill(Palette.line).frame(height: 1)
                Button(role: .destructive) { clear() } label: { row("모든 기록 지우기", detail: "빈 홈 화면을 확인할 때 써요.") }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .glassCard(cornerRadius: 18, fill: Color.white.opacity(0.05))
            if let message {
                Text(verbatim: message).font(.brand(13, scaling: .full)).foregroundStyle(Palette.focus)
            }
        }
        .fullScreenCover(item: $replay) { tour in
            DebugTourReplay(tour: tour)
        }
        .alert(Text(verbatim: "달력 범위 예시로 교체할까요?"), isPresented: $confirmingRangeSamples) {
            Button(role: .cancel) {} label: { Text(verbatim: "취소") }
            Button(role: .destructive) { loadRangeSamples() } label: { Text(verbatim: "교체") }
        } message: {
            Text(verbatim: "이 기기의 기존 기록과 초안을 교체해요.")
        }
    }

    private func row(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(.brand(16, .medium, scaling: .full))
            Text(verbatim: detail).font(.brand(13, scaling: .full)).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func load(years: Int = 3) {
        do {
            let archive = SampleGenerator.archive(years: years)
            try store.replaceAll(with: archive)
            message = "예시 기록 \(archive.days.count)일치를 넣었어요."
        } catch {
            message = "예시 기록을 넣지 못했어요: \(error.localizedDescription)"
        }
    }

    private func clear() {
        do {
            try store.replaceAll(with: RecordArchive(days: []))
            message = "모든 기록을 지웠어요."
        } catch {
            message = "지우지 못했어요: \(error.localizedDescription)"
        }
    }

    private func loadRangeSamples() {
        do {
            guard let url = Bundle.main.url(forResource: "calendar-range-records", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let archive = try JSONDecoder.tokipin.decode(RecordArchive.self, from: Data(contentsOf: url))
            try store.replaceAll(with: archive)
            message = "달력 범위 예시 \(archive.days.count)일치를 넣었어요."
        } catch {
            message = "달력 범위 예시를 넣지 못했어요: \(error.localizedDescription)"
        }
    }
}

/// The settings presentation stays underneath the trial. Neither exit path runs personal launch routing.
private struct DebugTourReplay: View {
    let tour: SampleTour
    @Environment(UsageAnalytics.self) private var usage
    @Environment(\.dismiss) private var dismiss
    @State private var showsInvitation = false

    var body: some View {
        SampleTourHost(tour: tour) {
            if usage.isAvailable { showsInvitation = true } else { dismiss() }
        }
        .overlay(alignment: .topLeading) {
            if tour.panel == nil && !showsInvitation {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Palette.primary)
                .padding(.leading, 10).padding(.vertical, 2)
                .accessibilityLabel("닫기")
                .accessibilityIdentifier("debugReplay.close")
            }
        }
        // The invitation is the production UI. Its preview choices never call the SDK or persist a choice.
        .usageSharingInvitation(isPresented: $showsInvitation, onJoin: {}, onDismiss: { dismiss() })
    }
}
#endif

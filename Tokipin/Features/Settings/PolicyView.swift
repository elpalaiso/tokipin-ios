import SwiftUI

struct PolicyDocument {
    let title: String
    let blocks: [Block]

    enum Block {
        case status(String)
        case lead(String)
        case heading(String)
        case paragraph(String)
        case link(String, URL)
    }
}

struct PolicyView: View {
    let document: PolicyDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            // Same chrome as Tokipin에 한마디: "‹ 설정" glass capsule, then the title.
            VStack(alignment: .leading, spacing: 0) {
                GlassCapsuleButton(title: "설정", systemImage: "chevron.left") { dismiss() }
                    .accessibilityLabel("설정으로")
                    .padding(.top, 14)
                Text(document.title)
                    .brandFont(22, .semibold, scaling: .full)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 24)
                    .padding(.bottom, 14)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            Rectangle().fill(Palette.lineDivider).frame(height: 1).padding(.horizontal, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(document.blocks.indices, id: \.self) { index in
                        switch document.blocks[index] {
                        case let .status(text):
                            Text(text).brandFont(13, scaling: .full).foregroundStyle(Palette.accentFill)
                        case let .lead(text):
                            Text(text).brandFont(17, .medium, scaling: .full)
                        case let .heading(text):
                            Text(text).brandFont(17, .medium, scaling: .full)
                                .padding(.top, 12)
                                .accessibilityAddTraits(.isHeader)
                        case let .paragraph(text):
                            Text(text).brandFont(15, scaling: .full).foregroundStyle(Palette.textSecondary).lineSpacing(4)
                        case let .link(text, url):
                            Link(destination: url) { Text(text).underline() }
                                .brandFont(15, scaling: .full)
                                .foregroundStyle(Palette.accentFill)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
            }
        }
        .foregroundStyle(Palette.textPrimary)
        .background(Palette.surfaceSheet.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

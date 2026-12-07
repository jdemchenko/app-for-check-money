import SwiftUI

/// In-app legal / privacy documents shown from Settings → Documents.
enum AppDocument: String, CaseIterable, Identifiable {
    case privacy
    case dataSecurity
    case terms

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .privacy: return "docs.privacy.title"
        case .dataSecurity: return "docs.security.title"
        case .terms: return "docs.terms.title"
        }
    }

    /// Ordered section keys: `"docs.<id>.sN.title"` / `"docs.<id>.sN.body"`.
    var sectionCount: Int {
        switch self {
        case .privacy: return 15
        case .dataSecurity: return 8
        case .terms: return 7
        }
    }

    var sectionPrefix: String {
        switch self {
        case .privacy: return "docs.privacy"
        case .dataSecurity: return "docs.security"
        case .terms: return "docs.terms"
        }
    }
}

struct DocumentDetailView: View {
    let document: AppDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text(L10n.string("\(document.sectionPrefix).lead"))
                        .font(.body)
                        .themeSecondary()
                        .fixedSize(horizontal: false, vertical: true)

                    ForEach(1...document.sectionCount, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L10n.string("\(document.sectionPrefix).s\(index).title"))
                                .font(.headline.weight(.semibold))
                            Text(L10n.string("\(document.sectionPrefix).s\(index).body"))
                                .font(.subheadline)
                                .themeSecondary()
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let mail = URL(string: "mailto:checkmoney@mellowapps.app") {
                        Link(L10n.string("docs.contact.email"), destination: mail)
                            .font(.subheadline.weight(.semibold))
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, AppTheme.pageInset)
                .padding(.vertical, AppTheme.spaceGroup)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .liquidScreen()
            .navigationTitle(L10n.string(document.titleKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.string("common.close")) { dismiss() }
                }
            }
        }
    }
}

#Preview {
    DocumentDetailView(document: .privacy)
}

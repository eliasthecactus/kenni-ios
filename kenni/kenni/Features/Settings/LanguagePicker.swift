import SwiftUI

/// Adding a language only means extending `AppLanguage`.
struct LanguageList: View {
    @Environment(LanguageStore.self) private var languageStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(AppLanguage.allCases) { language in
            Button {
                languageStore.language = language
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(language.nativeName).font(.kenni(19, .semibold))
                        if language.englishName != language.nativeName {
                            Text(language.englishName)
                                .font(.kenni(15))
                                .foregroundStyle(Color.kenniSecondary)
                        }
                    }
                    Spacer()
                    if language == languageStore.language {
                        Image(systemName: "checkmark").font(.system(size: 17, weight: .bold))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.kenniFill)
            .accessibilityAddTraits(language == languageStore.language ? .isSelected : [])
        }
        .scrollContentBackground(.hidden)
        .kenniPage(L("Language"))
    }
}

/// For the welcome screen.
struct LanguagePickerButton: View {
    @Environment(LanguageStore.self) private var languageStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showList = false

    var body: some View {
        Button { showList = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "globe").font(.system(size: 16, weight: .bold))
                if !typeSize.isAccessibilitySize {
                    Text(languageStore.language.nativeName).font(.kenni(17, .semibold))
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Color.kenniFill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(L("Language")))
        .accessibilityValue(Text(languageStore.language.nativeName))
        .sheet(isPresented: $showList) {
            NavigationStack {
                LanguageList()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(L("Done")) { showList = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

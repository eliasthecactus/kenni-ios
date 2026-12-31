import SwiftUI
import SwiftData

/// Edit the user's own name after onboarding. Changes are local: the new name
/// reaches a contact only the next time they scan your seal.
struct EditProfileView: View {
    @Environment(IdentityStore.self) private var identityStore
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var profiles: [UserProfile]
    @State private var name = ""

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 16) {
                NameField(name: $name)
                Text(L("People who already have your seal keep seeing your old name until they scan it again.")).kenniNote()
                Spacer(minLength: 16)
                Button(L("Save")) { save() }
                    .buttonStyle(.kenniPrimary)
                    .disabled(trimmed.isEmpty)
            }
        }
        .kenniPage(L("Your name"))
        .onAppear { name = profiles.first?.name ?? "" }
    }

    private func save() {
        if let profile = profiles.first {
            profile.name = trimmed
        } else {
            modelContext.insert(UserProfile(name: trimmed))
        }
        try? modelContext.save()
        // Keep the vault's display name (shown in the restore chooser) in step.
        identityStore.updateStoredName(trimmed)
        dismiss()
    }
}

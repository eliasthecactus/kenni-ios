import SwiftUI
import SwiftData

/// Shown before a new key is added. Warns loudly when the name is already taken
/// by another key: the "it's me, I have a new phone" scam.
struct ContactPreview: View {
    let bundle: IdentityBundle
    let method: ExchangeMethod
    let onAdd: (String?) -> Void
    let onCancel: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Query private var contacts: [Contact]
    @State private var nickname = ""
    @State private var acknowledgedClash = false

    private var clash: Contact? { Contact.nameClash(bundle.name, in: contacts, excluding: bundle.id) }

    var body: some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    CircleButton(icon: "xmark", label: L("Cancel"), action: onCancel)
                    Spacer()
                }
                SealView(key: bundle.id, size: 220,
                         color: clash == nil ? .kenniInk : .kenniDanger, line: 0.8,
                         condition: .unfinished)
                    .frame(maxWidth: .infinity)
                    .padding(.top, -30)
                if let clash { clashWarning(clash) } else { intro }
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("What do you call them?")).font(.kenni(17, .heavy))
                    TextField(bundle.name, text: $nickname)
                        .font(.kenni(20))
                        .textContentType(.name)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 56)
                        .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                FactRow(label: L("Fingerprint")) {
                    FingerprintText(fingerprint: bundle.fingerprint, size: 15)
                }
                Spacer(minLength: 8)
                Button(clash == nil ? L("Add %@", shownName) : L("Add as a separate person")) {
                    onAdd(nickname.isEmpty ? nil : nickname)
                }
                .buttonStyle(clash == nil ? .kenniPrimary : .kenniDanger)
                .disabled(!canAdd)
                if clash != nil {
                    Button(L("Don't add"), action: onCancel).buttonStyle(.kenniPrimary)
                }
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
    }

    private var shownName: String {
        let trimmed = nickname.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? bundle.name : trimmed
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(bundle.name).kenniHeading(40)
            Text(method == .link
                 ? L("A link is a good start. Meet once and scan each other to complete the seal.")
                 : L("Is this the person in front of you? Then add them."))
                .kenniNote(18)
        }
    }

    private var canAdd: Bool {
        guard let clash else { return true }
        let trimmed = nickname.trimmingCharacters(in: .whitespaces)
        return acknowledgedClash && !trimmed.isEmpty
            && Contact.nameClash(trimmed, in: contacts, excluding: bundle.id) == nil
            && trimmed.caseInsensitiveCompare(clash.displayName) != .orderedSame
    }

    private func clashWarning(_ clash: Contact) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("You already have a %@, with a different seal", clash.displayName)).kenniHeading(34)
            Text(L("“It's me, I have a new phone” is a common scam. Only add this if %@ told you in person, and give it a different name.",
                   clash.displayName)).kenniNote(18)
            Toggle(isOn: $acknowledgedClash) {
                Text(L("I checked this with them")).font(.kenni(18, .semibold))
            }
            .tint(.kenniDanger)
            .padding(.vertical, 4)
        }
        .onAppear {
            if nickname.isEmpty { nickname = L("%@ (new phone)", clash.displayName) }
        }
    }
}

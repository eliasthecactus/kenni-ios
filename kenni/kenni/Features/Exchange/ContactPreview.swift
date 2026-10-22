import SwiftUI
import SwiftData

/// Saves a scanned or linked identity card. Existing contacts keep the label
/// you know them by: if their card now carries a different name, the old one
/// stays as your nickname and the change is shown on their page.
@MainActor
enum ContactSaver {
    static func save(_ bundle: IdentityBundle, method: ExchangeMethod, nickname: String?,
                     contacts: [Contact], in context: ModelContext) throws {
        let nickname = nickname?.trimmingCharacters(in: .whitespaces)
        if let existing = contacts.first(where: { $0.idKey == bundle.id }) {
            if existing.name != bundle.name {
                if existing.nickname == nil { existing.nickname = existing.name }
                existing.previousName = existing.name
                existing.name = bundle.name
            }
            existing.kaKey = bundle.ka
            if let nickname, !nickname.isEmpty, nickname != existing.displayName {
                existing.nickname = nickname
            }
        } else {
            let custom = (nickname?.isEmpty == false && nickname != bundle.name) ? nickname : nil
            context.insert(Contact(idKey: bundle.id, kaKey: bundle.ka, name: bundle.name,
                                   method: method, nickname: custom))
        }
        try context.save()
    }
}

/// Shown before a new key is added. Warns loudly when the name is already taken
/// by another key — the "it's me, I have a new phone" scam.
struct ContactPreview: View {
    let bundle: IdentityBundle
    let method: ExchangeMethod
    let onAdd: (String?) -> Void
    let onCancel: () -> Void
    @Query private var contacts: [Contact]
    @State private var nickname = ""
    @State private var acknowledgedClash = false

    private var existing: Contact? { contacts.first { $0.idKey == bundle.id } }
    private var clash: Contact? { Contact.nameClash(bundle.name, in: contacts, excluding: bundle.id) }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: clash == nil ? "person.crop.circle.badge.plus"
                                               : "person.crop.circle.badge.exclamationmark")
                    .font(.system(size: 52))
                    .foregroundStyle(clash == nil ? AnyShapeStyle(KenniGradient.cool)
                                                  : AnyShapeStyle(Color.kenniAmber))
                    .padding(.top, 16)
                    .accessibilityHidden(true)
                Text(bundle.name)
                    .font(.title2.bold())
                FingerprintBadge(fingerprint: bundle.fingerprint)

                if let existing {
                    Text(existing.name == bundle.name
                         ? L("You already have %@. This refreshes their card.", existing.displayName)
                         : L("This is %@ — their card now says “%@”.", existing.displayName, bundle.name))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else if let clash {
                    clashWarning(clash)
                } else {
                    Text(method == .link
                         ? L("Received via link. A link is a good start — scanning each other in person makes it trustworthy.")
                         : L("Signature checked. If you're together, compare this fingerprint with their screen."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if existing == nil {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("Name in your contacts"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField(bundle.name, text: $nickname)
                            .padding(12)
                            .background(Color.kenniCard, in: RoundedRectangle(cornerRadius: 12))
                            .textContentType(.name)
                    }
                }

                Button(clash != nil && existing == nil ? L("Add as a separate contact") : L("Add contact")) {
                    onAdd(nickname.isEmpty ? nil : nickname)
                }
                .buttonStyle(KenniPrimaryButtonStyle(
                    isEnabled: canAdd,
                    fill: clash != nil && existing == nil ? .kenniAmber : .white))
                .disabled(!canAdd)
                Button(L("Cancel"), action: onCancel)
                    .buttonStyle(KenniSecondaryButtonStyle())
            }
            .padding(24)
        }
        .background(Color.kenniBackground)
        .onAppear {
            if let clash, nickname.isEmpty {
                nickname = L("%@ (new key)", clash.displayName)
            }
        }
    }

    private var canAdd: Bool {
        guard existing == nil, let clash else { return true }
        let trimmed = nickname.trimmingCharacters(in: .whitespaces)
        return acknowledgedClash && !trimmed.isEmpty
            && Contact.nameClash(trimmed, in: contacts, excluding: bundle.id) == nil
            && trimmed.caseInsensitiveCompare(clash.displayName) != .orderedSame
    }

    private func clashWarning(_ clash: Contact) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L("You already have a %@ with a different key", clash.displayName),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.bold())
                .foregroundStyle(Color.kenniAmber)
            Text(L("Scammers often claim “it's me, I have a new phone”. Only add this if %@ told you so in person or on a channel you already trust — and give it a different name.", clash.displayName))
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle(L("I checked this with them"), isOn: $acknowledgedClash)
                .font(.footnote.weight(.semibold))
                .tint(.kenniAmber)
        }
        .padding(14)
        .background(Color.kenniAmber.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
    }
}

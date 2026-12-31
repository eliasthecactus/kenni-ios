import SwiftUI
import SwiftData

/// Opened by kenni://x?b=<bundle> links. The identity card rides inside the
/// link: decode it, show who it is, and add them. No server, no website.
struct AddFromLinkView: View {
    let bundleParam: String
    let onClose: () -> Void
    @Environment(IdentityStore.self) private var identityStore
    @Environment(\.modelContext) private var modelContext
    @Query private var contacts: [Contact]

    private enum Phase {
        case loading
        case preview(IdentityBundle)
        case added(Contact)
        case known(Contact)
        case ownCode
        case invalid
    }

    @State private var phase: Phase = .loading

    var body: some View {
        Group {
            switch phase {
            case .loading:
                Color.kenniGround.ignoresSafeArea()
            case .preview(let bundle):
                ContactPreview(bundle: bundle, method: .link,
                               onAdd: { add(bundle, nickname: $0) }, onCancel: onClose)
            case .added(let contact):
                PersonResult(contact: contact, title: L("%@ is added", contact.displayName),
                             text: L("The seal stays unfinished until you meet and scan each other.")) { onClose() }
            case .known(let contact):
                PersonResult(contact: contact, title: L("You already have %@", contact.displayName),
                             text: L("Their card is up to date now.")) { onClose() }
            case .ownCode:
                info(title: L("That's your own link"),
                     text: L("Send it to someone you trust. They open it on their phone."))
            case .invalid:
                info(title: L("This link doesn't work"),
                     text: L("It may have been cut off. Ask them to send it again."))
            }
        }
        .onAppear(perform: decode)
    }

    private func info(title: String, text: String) -> some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).kenniHeading(40).padding(.top, 40)
                Text(text).kenniNote(19)
                Spacer(minLength: 20)
                Button(L("Done")) { onClose() }.buttonStyle(.kenniPrimary)
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
    }

    private func decode() {
        guard case .loading = phase else { return }
        guard let bundle = IdentityBundle(linkParam: bundleParam) else {
            phase = .invalid
            return
        }
        guard bundle.id != identityStore.identity?.publicKey else {
            phase = .ownCode
            return
        }
        if contacts.contains(where: { $0.idKey == bundle.id }) {
            phase = (try? ContactBook.save(bundle, method: .link, in: modelContext)).map { .known($0) } ?? .invalid
        } else {
            phase = .preview(bundle)
        }
    }

    private func add(_ bundle: IdentityBundle, nickname: String?) {
        phase = (try? ContactBook.save(bundle, method: .link, nickname: nickname, in: modelContext))
            .map { .added($0) } ?? .invalid
    }
}

/// A short, calm result about one person: their seal, a sentence, done.
struct PersonResult: View {
    let contact: Contact
    let title: String
    let text: String
    let onDone: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 14) {
                SealView(key: contact.idKey, size: 230, color: contact.color.tint(scheme), line: 0.8,
                         condition: contact.sealCondition)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                Text(title).kenniHeading(40)
                Text(text).kenniNote(19)
                Spacer(minLength: 20)
                Button(L("Done"), action: onDone).buttonStyle(.kenniPrimary)
            }
        }
        .background(Color.kenniGround.ignoresSafeArea())
        .foregroundStyle(Color.kenniInk)
    }
}

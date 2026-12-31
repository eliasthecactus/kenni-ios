import SwiftUI
import SwiftData
import UIKit

enum PeopleRoute: Hashable {
    /// "How is Nora contacting you?"
    case ask(Contact)
    /// Everything about one person.
    case person(Contact)
}

/// "Who's contacting you?" Tap a person, say how they're contacting you, done.
struct HomeView: View {
    @Binding var tab: MainTab
    @Query private var contacts: [Contact]
    @Query(sort: \VerificationRecord.date, order: .reverse) private var records: [VerificationRecord]
    @State private var path: [PeopleRoute] = []
    @State private var showSettings = false
    @State private var showExchange = false
    @State private var search = ""

    /// Below this many people, searching is slower than looking.
    private static let searchThreshold = 9
    private static let tileCount = 4

    var body: some View {
        let ordered = PeopleOrder.sorted(contacts, records: records)
        let filtered = search.isEmpty ? ordered : ordered.filter {
            $0.displayName.localizedCaseInsensitiveContains(search)
                || $0.name.localizedCaseInsensitiveContains(search)
        }
        let tiles = search.isEmpty ? Array(filtered.prefix(Self.tileCount)) : []

        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 12) {
                        Text(L("Who's contacting you?")).kenniHeading(36)
                        CircleButton(icon: "slider.horizontal.3", label: L("Settings")) {
                            showSettings = true
                        }
                    }
                    if contacts.isEmpty {
                        emptyState
                    } else {
                        if contacts.count >= Self.searchThreshold { searchField }
                        PeopleTiles(contacts: tiles) { path.append(.ask($0)) }
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(filtered.dropFirst(tiles.count), id: \.persistentModelID) { contact in
                                NavigationLink(value: route(for: contact)) { PersonRow(contact: contact) }
                                    .buttonStyle(.plain)
                            }
                            if search.isEmpty { addRow }
                        }
                    }
                    BackupOffer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 24)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) { MainTabBar(tab: $tab) }
            .kenniScreen()
            .navigationDestination(for: PeopleRoute.self) { route in
                switch route {
                case .ask(let contact): AskView(contact: contact) { path.append(.person(contact)) }
                case .person(let contact): PersonView(contact: contact)
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $showExchange) { MeetView() }
        }
    }

    /// Someone you've never met in person first needs the explanation why a check
    /// proves less.
    private func route(for contact: Contact) -> PeopleRoute {
        contact.isSealComplete ? .ask(contact) : .person(contact)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .bold))
                .accessibilityHidden(true)
            TextField(L("Search"), text: $search)
                .font(.kenni(18))
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var addRow: some View {
        Button { showExchange = true } label: {
            HStack(spacing: 14) {
                CircleIcon(icon: "plus", size: 48)
                Text(L("Add someone")).font(.kenni(19, .semibold))
                Spacer(minLength: 0)
            }
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(PersonColor.blue.base)
                SealView(key: Data("kenni/empty".utf8), size: 300, color: PersonColor.blue.line,
                         line: 0.65, condition: .unfinished)
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            Text(L("Start with one person you trust")).kenniHeading(28)
            Text(L("Meet, scan each other's seal, and from then on you can check that it's really them.")).kenniNote(18)
            Button(L("Add someone")) { showExchange = true }
                .buttonStyle(.kenniPrimary)
        }
    }
}

/// Family first, then whoever you checked most recently, then by name.
@MainActor
enum PeopleOrder {
    static func sorted(_ contacts: [Contact], records: [VerificationRecord]) -> [Contact] {
        let lastCheck = Dictionary(records.map { ($0.contactIdKey, $0.date) }, uniquingKeysWith: max)
        return contacts.sorted { a, b in
            if a.family != b.family { return a.family }
            if a.isSealComplete != b.isSealComplete { return a.isSealComplete }
            let (checkA, checkB) = (lastCheck[a.idKey] ?? .distantPast, lastCheck[b.idKey] ?? .distantPast)
            if checkA != checkB { return checkA > checkB }
            return a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
        }
    }
}

/// The four people you're most likely to check, in their colours.
private struct PeopleTiles: View {
    let contacts: [Contact]
    let open: (Contact) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Two columns get too narrow for a name at the largest text sizes.
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12),
                            count: typeSize.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(contacts, id: \.persistentModelID) { contact in
                Button { open(contact) } label: { PersonTile(contact: contact, height: 160) }
                    .buttonStyle(.plain)
            }
        }
    }
}

/// A person as a solid block of their colour, with their seal in the corner.
struct PersonTile: View {
    let contact: Contact
    let height: CGFloat
    var nameSize: CGFloat = 26
    var sealSize: CGFloat = 168

    var body: some View {
        contact.color.base
            .frame(minHeight: height)
            .overlay(alignment: .topTrailing) {
                SealView(key: contact.idKey, size: sealSize, color: contact.color.line, line: 0.8,
                         condition: contact.sealCondition)
                    .offset(x: sealSize * 0.21, y: -sealSize * 0.24)
            }
            .overlay(alignment: .topLeading) {
                ContactPhoto(contact: contact, size: 44).padding(14)
            }
            .overlay(alignment: .bottomLeading) {
                Text(contact.displayName)
                    .font(.kenni(nameSize, .heavy).leading(.tight))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(contact.displayName))
            .accessibilityHint(Text(L("Checks that it's really them")))
    }
}

private struct PersonRow: View {
    let contact: Contact
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 14) {
            SealView(key: contact.idKey, size: 48, color: contact.color.tint(scheme), line: 1.4,
                     condition: contact.sealCondition)
            VStack(alignment: .leading, spacing: 1) {
                Text(contact.displayName).font(.kenni(19, .semibold))
                if !contact.isSealComplete {
                    Text(L("Seal unfinished. Meet once to complete it."))
                        .font(.kenni(15))
                        .foregroundStyle(Color.kenniSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            ContactPhoto(contact: contact, size: 40)
        }
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The photo you added yourself, if there is one. It never leaves this phone.
struct ContactPhoto: View {
    let contact: Contact
    let size: CGFloat

    var body: some View {
        if let data = contact.avatarData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .accessibilityHidden(true)
        }
    }
}

/// Asked once: people who used KENNI before version 2 have no contact backup.
private struct BackupOffer: View {
    @Query private var contacts: [Contact]
    @State private var isWorking = false

    var body: some View {
        if !RelaySync.shared.hasOfferedBackup, !contacts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("Keep your people if you lose this phone")).font(.kenni(21, .heavy))
                Text(L("KENNI can store your contacts encrypted. Only your recovery phrase or your iCloud Keychain can open them.")).kenniNote()
                Button {
                    isWorking = true
                    Task {
                        await RelaySync.shared.enableBackup()
                        isWorking = false
                    }
                } label: {
                    if isWorking { ProgressView().tint(.kenniGround) } else { Text(L("Back up my contacts")) }
                }
                .buttonStyle(.kenniPrimary)
                .disabled(isWorking)
                Button(L("No, thanks")) { RelaySync.shared.dismissBackupOffer() }
                    .buttonStyle(.kenniText)
            }
            .padding(20)
            .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}

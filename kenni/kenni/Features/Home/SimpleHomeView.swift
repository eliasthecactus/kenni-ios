import SwiftUI
import SwiftData

/// Simple mode: one big block per person, and a button for when you're unsure.
struct SimpleHomeView: View {
    @Environment(IdentityStore.self) private var identityStore
    @Query private var contacts: [Contact]
    @Query private var records: [VerificationRecord]
    @State private var path: [PeopleRoute] = []
    @State private var showExchange = false
    @State private var showSettings = false
    @State private var showCompanies = false
    @State private var help: HelpState = .idle
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum HelpState: Equatable {
        case idle, sending
        case sent(String)
        case failed(String)
    }

    private var ordered: [Contact] { PeopleOrder.sorted(contacts, records: records) }

    /// Whoever already gets your alerts, otherwise the first family member.
    private var helper: Contact? {
        ordered.first(where: \.isHelper) ?? ordered.first(where: \.family)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 12) {
                        Text(L("Who says they're calling?")).kenniHeading(42)
                        CircleButton(icon: "slider.horizontal.3", label: L("Settings")) {
                            showSettings = true
                        }
                    }
                    if helpScrolls { helpButton.padding(.horizontal, -20) }
                    ForEach(ordered, id: \.persistentModelID) { contact in
                        Button { path.append(.ask(contact)) } label: {
                            PersonTile(contact: contact, height: 178, nameSize: 40, sealSize: 236)
                        }
                        .buttonStyle(.plain)
                    }
                    Button { showExchange = true } label: {
                        Label(L("Add someone"), systemImage: "plus")
                    }
                    .buttonStyle(.kenniSecondary)
                    Button { showCompanies = true } label: {
                        Label(L("Check a bank or company"), systemImage: "building.2")
                    }
                    .buttonStyle(.kenniSecondary)
                }
                .padding(20)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { if !helpScrolls { helpButton } }
            .kenniScreen()
            .navigationDestination(for: PeopleRoute.self) { route in
                switch route {
                case .ask(let contact): AskView(contact: contact) { path.append(.person(contact)) }
                case .person(let contact): PersonView(contact: contact)
                }
            }
            .fullScreenCover(isPresented: $showExchange) { MeetView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .fullScreenCover(isPresented: $showCompanies) { CompaniesView(tab: nil) }
        }
    }

    /// With very large text the button would cover half of the people.
    private var helpScrolls: Bool { typeSize >= .accessibility2 }

    @ViewBuilder
    private var helpButton: some View {
        if let helper {
            VStack(spacing: 10) {
                switch help {
                case .sent(let name):
                    Text(L("%@ has been told. Don't agree to anything until you two have talked.", name))
                        .font(.kenni(18, .semibold))
                        .multilineTextAlignment(.center)
                case .failed(let name):
                    Text(L("The message didn't get through. Call %@ yourself.", name))
                        .font(.kenni(18, .semibold))
                        .foregroundStyle(Color.kenniDanger)
                        .multilineTextAlignment(.center)
                case .idle, .sending:
                    EmptyView()
                }
                Button {
                    Task { await askForHelp(helper) }
                } label: {
                    if help == .sending { ProgressView().tint(.kenniGround) } else {
                        Text(L("I'm unsure. Ask %@ to help", helper.displayName))
                    }
                }
                .buttonStyle(.kenni(.filled(.kenniInk, text: .kenniGround), height: 76, fontSize: 21))
                .disabled(help == .sending)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color.kenniGround.ignoresSafeArea(edges: .bottom))
        }
    }

    private func askForHelp(_ helper: Contact) async {
        guard let identity = identityStore.identity else { return }
        help = .sending
        let reached = await FamilyAlerts.askForHelp(from: helper, identity: identity)
        help = reached ? .sent(helper.displayName) : .failed(helper.displayName)
    }
}

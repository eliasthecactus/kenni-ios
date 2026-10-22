import SwiftUI
import SwiftData

/// Simple mode: one question per person — "is it really them?" — with big
/// buttons and nothing else in the way. Family comes first.
struct SimpleHomeView: View {
    @Environment(NetworkMonitor.self) private var network
    @Query private var contacts: [Contact]
    @State private var checking: Contact?
    @State private var offline: Contact?
    @State private var showExchange = false
    @State private var showSettings = false
    @State private var showBusiness = false

    private var ordered: [Contact] {
        contacts.sorted {
            if $0.family != $1.family { return $0.family }
            return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(L("Someone calls and says it's family? Tap their name. Their phone has to confirm."))
                        .font(.title3)
                        .foregroundStyle(.secondary)

                    if contacts.isEmpty {
                        Button(L("Add your first contact")) { showExchange = true }
                            .buttonStyle(KenniPrimaryButtonStyle())
                    }

                    ForEach(ordered, id: \.persistentModelID) { contact in
                        Button {
                            if network.isOnline { checking = contact } else { offline = contact }
                        } label: {
                            HStack(spacing: 16) {
                                Text(contact.initials)
                                    .font(.title2.bold())
                                    .frame(width: 64, height: 64)
                                    .background(Color.kenniBackground, in: Circle())
                                    .overlay(Circle().strokeBorder(KenniGradient.cool, lineWidth: 2))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(contact.displayName)
                                        .font(.title2.bold())
                                        .foregroundStyle(.primary)
                                    Text(L("Is it really %@?", contact.displayName))
                                        .font(.body)
                                        .foregroundStyle(.secondary)
                                }
                                .multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "person.fill.questionmark")
                                    .font(.title)
                                    .foregroundStyle(KenniGradient.brand)
                                    .accessibilityHidden(true)
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity)
                            .background(Color.kenniCard, in: RoundedRectangle(cornerRadius: 22))
                        }
                        .buttonStyle(.plain)
                    }

                    VStack(spacing: 12) {
                        Button {
                            showExchange = true
                        } label: {
                            Label(L("Add someone"), systemImage: "qrcode")
                        }
                        .buttonStyle(KenniSecondaryButtonStyle())
                        Button {
                            showBusiness = true
                        } label: {
                            Label(L("Check a bank or company"), systemImage: "building.2.fill")
                        }
                        .buttonStyle(KenniSecondaryButtonStyle())
                    }
                    .padding(.top, 8)
                }
                .padding(20)
            }
            .background(Color.kenniBackground)
            .navigationTitle("KENNI")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape.fill") }
                        .accessibilityLabel(Text(L("Settings")))
                }
            }
            .sheet(item: $checking) { VerifyCallView(contact: $0) }
            .sheet(item: $offline) { OfflineVerifyView(contact: $0) }
            .sheet(isPresented: $showExchange) { ExchangeView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showBusiness) { BusinessIdentificationView() }
        }
        .tint(.kenniBlue)
    }
}

extension Contact: Identifiable {}

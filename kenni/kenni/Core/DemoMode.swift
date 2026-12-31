#if DEBUG
import Foundation
import SwiftData

/// Screenshot/e2e support, DEBUG builds only.
///
///   --demo               seed a deterministic identity, profile and contacts
///   --screen <name>      render one screen directly, see `DemoScreenHost`
///   --request <id>       request id for the incoming screen
///   --fresh              start as after installing (Simulator only, it erases everything)
///
/// Everything is deterministic: the own identity and all demo contacts derive from
/// fixed entropy, so external test scripts can sign as "Ladina" and the app will
/// recognize her.
enum DemoMode {
    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains("--demo")
    }

    static var screen: String? {
        argumentValue(after: "--screen")
    }

    static var requestID: String? {
        argumentValue(after: "--request")
    }

    /// For UI tests. Never on a real phone: this would also erase the identity in
    /// the developer's own iCloud Keychain.
    static func eraseIfAsked(container: ModelContainer) {
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.arguments.contains("--fresh") else { return }
        try? SeedVault.wipeAll()
        if let domain = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: domain)
        }
        let context = container.mainContext
        try? context.delete(model: Contact.self)
        try? context.delete(model: UserProfile.self)
        try? context.delete(model: VerificationRecord.self)
        try? context.save()
        #endif
    }

    private static func argumentValue(after flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag),
              arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    static let ownEntropy = Data(repeating: 0xAA, count: 16)

    static func contactIdentity(_ seed: UInt8) throws -> KenniIdentity {
        try KenniIdentity(entropy: Data(repeating: seed, count: 16))
    }

    static func seed(identityStore: IdentityStore, container: ModelContainer) {
        guard isActive else { return }
        do {
            if !identityStore.isOnboarded {
                try identityStore.adopt(KenniIdentity(entropy: ownEntropy), name: "Elias", iCloudBackup: false)
            }
            if identityStore.identity == nil {
                identityStore.loadFromVault()
            }

            let context = container.mainContext
            if try context.fetch(FetchDescriptor<UserProfile>()).isEmpty {
                context.insert(UserProfile(name: "Elias"))
            }
            if try context.fetch(FetchDescriptor<Contact>()).isEmpty,
               identityStore.identity != nil {
                let demo: [(name: String, seed: UInt8, met: Bool, method: ExchangeMethod)] = [
                    ("Ladina", 0x01, true, .qr),
                    ("Marco", 0x02, true, .qr),
                    ("Sara", 0x03, true, .qr),
                    ("Beat", 0x04, true, .qr),
                    ("Nora", 0x05, true, .qr),
                    ("Tim", 0x06, false, .link),
                ]
                for (index, person) in demo.enumerated() {
                    let identity = try contactIdentity(person.seed)
                    let contact = Contact(
                        idKey: identity.publicKey,
                        kaKey: identity.agreementKey.publicKey.rawRepresentation,
                        name: person.name,
                        trustLevel: person.met ? .verified : .exchanged,
                        method: person.method,
                        addedAt: Date().addingTimeInterval(-Double(40 - index) * 86_400))
                    contact.colorIndex = index
                    contact.family = index == 0
                    if person.met {
                        contact.verifiedAt = Date().addingTimeInterval(-2 * 86_400)
                        context.insert(VerificationRecord(
                            contactIdKey: contact.idKey, kind: .inPerson, outcome: .passed,
                            date: Date().addingTimeInterval(-2 * 86_400)))
                        context.insert(VerificationRecord(
                            contactIdKey: contact.idKey, kind: .call, outcome: .passed,
                            date: Date().addingTimeInterval(-3_600 * Double(index + 1))))
                    }
                    context.insert(contact)
                }
            }
            try context.save()
        } catch {
            assertionFailure("demo seeding failed: \(error)")
        }
    }
}

import SwiftUI
import CryptoKit

/// Renders one screen directly for screenshots, without navigating there.
struct DemoScreenHost: View {
    let screen: String
    @Query(sort: \Contact.name) private var contacts: [Contact]
    @State private var tab = MainTab.people

    var body: some View {
        if let met = contacts.first(where: { $0.name == "Ladina" }),
           let unmet = contacts.first(where: { $0.name == "Tim" }) {
            switch screen {
            case "ask": AskView(contact: met) {}
            case "livecheck": CheckView(contact: met, channel: .phone) {}
            case "confirmed": ConfirmedView(contact: met, title: L("It's really %@", met.displayName), onDone: {}) {
                Text(ConversationChannel.phone.confirmation(from: met.displayName, when: RelativeTime.text(from: .now.addingTimeInterval(-4), to: .now)))
                    .kenniBody(20)
                Text(L("KENNI confirms the person, not the request. If it's about money or codes, still ask why.")).kenniBody(17)
            }
            case "alarm": AlarmView(contact: met, title: ConversationChannel.phone.alarmTitle(met.displayName),
                                    message: ConversationChannel.phone.denial(from: met.displayName),
                                    firstStep: ConversationChannel.phone.firstStep, onDone: {})
            case "code": SpokenCodeView(contact: met)
            case "person": NavigationStack { PersonView(contact: met) }
            case "unfinished": NavigationStack { PersonView(contact: unmet) }
            case "meet": MeetView(contact: unmet)
            case "seal": MainView(tab: .seal)
            case "companies": MainView(tab: .companies)
            case "simple": SimpleHomeView()
            case "settings": SettingsView()
            case "reset": ResetView()
            case "onboarding": OnboardingFlow()
            case "incoming":
                if let requestID = DemoMode.requestID {
                    IncomingRequestView(requestID: requestID) {}
                }
            default: MainView()
            }
        }
    }
}
#endif

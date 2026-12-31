import SwiftUI
import SwiftData
import ContactsUI

/// Someone is pretending to be a contact. Red, the torn seal, plain words and
/// three things to do.
struct AlarmView: View {
    let contact: Contact
    let title: String
    let message: String
    let firstStep: String
    let onDone: () -> Void
    @Environment(IdentityStore.self) private var identityStore
    @Query private var contacts: [Contact]
    @State private var warning: WarningState = .idle

    private enum WarningState { case idle, sending, sent, failed }

    /// Told automatically by `VerificationLog`.
    private var alreadyWarned: [Contact] {
        contacts.filter { $0.isHelper && $0.idKey != contact.idKey }
    }

    private var family: [Contact] {
        contacts.filter { $0.family && !$0.isHelper && $0.idKey != contact.idKey }
    }

    var body: some View {
        FloodScreen(color: PersonColor.danger.base) {
            VStack(alignment: .leading, spacing: 14) {
                FittingSeal(size: 226) {
                    SealView(key: contact.idKey, size: $0, color: PersonColor.danger.line, line: 0.9,
                             condition: .broken)
                }
                .padding(.bottom, 6)
                Text(title).kenniHeading(46)
                Text(message).kenniBody(20)
                VStack(alignment: .leading, spacing: 8) {
                    StepRow(number: 1, text: firstStep)
                    StepRow(number: 2, text: L("Send no money, codes or passwords."))
                    StepRow(number: 3, text: L("Call the real %@ on your saved number.", contact.displayName))
                }
                .padding(.top, 4)
                if !alreadyWarned.isEmpty || warning == .sent {
                    Text(L("Warned: %@", (alreadyWarned + (warning == .sent ? family : []))
                        .map(\.displayName).formatted(.list(type: .and).locale(LanguageStore.shared.locale))))
                        .kenniBody(18)
                        .bold()
                }
                Spacer(minLength: 20)
                CallButton(contact: contact, title: L("Call the real %@", contact.displayName),
                           style: .kenni(.filled(.white, text: PersonColor.danger.base)))
                if !family.isEmpty, warning != .sent {
                    Button {
                        Task { await warnFamily() }
                    } label: {
                        switch warning {
                        case .sending: ProgressView().tint(.white)
                        case .failed: Text(L("That didn't work. Try again"))
                        default: Text(L("Warn my family"))
                        }
                    }
                    .buttonStyle(.kenni(.outlined(.white)))
                    .disabled(warning == .sending)
                }
                Button(L("Done"), action: onDone)
                    .buttonStyle(.kenni(.plain(.white), height: 48))
            }
        }
        .interactiveDismissDisabled()
    }

    private func warnFamily() async {
        guard let identity = identityStore.identity else { return }
        warning = .sending
        let reached = await FamilyAlerts.send(about: contact, outcome: .denied, to: family,
                                              identity: identity)
        warning = reached > 0 ? .sent : .failed
    }
}

/// Calls the number saved for a contact. Without one, it lets you pick the
/// person from the phone's own contacts: never a number from the conversation.
struct CallButton: View {
    let contact: Contact
    let title: String
    let style: KenniButtonStyle
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @State private var showPicker = false

    var body: some View {
        Button(title) {
            if let number = contact.phoneNumber { call(number) } else { showPicker = true }
        }
        .buttonStyle(style)
        .background {
            PhoneNumberPicker(isPresented: $showPicker) { number in
                contact.phoneNumber = number
                ContactBook.save(modelContext)
                call(number)
            }
        }
    }

    private func call(_ number: String) {
        let dialable = number.filter { $0.isNumber || $0 == "+" }
        guard let url = URL(string: "tel:\(dialable)") else { return }
        openURL(url)
    }
}

/// The system contact picker. KENNI only ever sees the one number you tap and
/// needs no access to your contacts.
struct PhoneNumberPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let onPick: (String) -> Void

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        context.coordinator.parent = self
        guard isPresented, host.presentedViewController == nil else { return }
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        picker.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count == 1")
        DispatchQueue.main.async { host.present(picker, animated: true) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        var parent: PhoneNumberPicker
        init(parent: PhoneNumberPicker) { self.parent = parent }

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
            parent.isPresented = false
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            finish(contact.phoneNumbers.first?.value.stringValue)
        }

        func contactPicker(_ picker: CNContactPickerViewController,
                           didSelect property: CNContactProperty) {
            finish((property.value as? CNPhoneNumber)?.stringValue)
        }

        private func finish(_ number: String?) {
            parent.isPresented = false
            if let number { parent.onPick(number) }
        }
    }
}

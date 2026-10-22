import SwiftUI

/// Full-screen warning when a check says someone is impersonating a contact.
/// Plain words, one clear instruction: end the conversation.
struct ScamAlertView: View {
    let title: String
    let message: String
    let onDone: () -> Void

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.kenniCoral, Color(hex: 0x7A1020)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 22) {
                    Image(systemName: "exclamationmark.octagon.fill")
                        .font(.system(size: 88, weight: .bold))
                        .foregroundStyle(.white)
                        .symbolEffect(.pulse, options: .repeating)
                        .padding(.top, 40)
                        .accessibilityHidden(true)
                    Text(L("Stop — hang up now"))
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                    Text(message)
                        .multilineTextAlignment(.center)
                    VStack(alignment: .leading, spacing: 14) {
                        step("phone.down.fill", L("End the call or chat. Don't send money, codes or passwords."))
                        step("person.fill.checkmark", L("Reach the real person on a number you already know."))
                        step("person.2.fill", L("If you're unsure, ask someone you trust before you do anything."))
                    }
                    .padding(18)
                    .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 18))
                    Button(L("I understand"), action: onDone)
                        .buttonStyle(KenniPrimaryButtonStyle())
                        .padding(.top, 8)
                }
                .foregroundStyle(.white)
                .padding(24)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func step(_ icon: String, _ text: String) -> some View {
        Label {
            Text(text).font(.body.weight(.medium))
        } icon: {
            Image(systemName: icon).frame(width: 28)
        }
    }
}

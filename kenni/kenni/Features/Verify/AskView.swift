import SwiftUI

/// "How is Nora contacting you?" The answer becomes part of the signed question.
struct AskView: View {
    let contact: Contact
    let openPerson: () -> Void
    @Environment(NetworkMonitor.self) private var network
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var channel: ConversationChannel?
    @State private var showMeet = false
    @State private var showCodes = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                options
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(alignment: .top) {
            // Keeps the colour when the page is pulled down.
            contact.color.base.frame(height: 400).ignoresSafeArea()
        }
        .kenniScreen()
        .statusBarStyle(.lightContent)
        .fullScreenCover(item: $channel) { channel in
            CheckView(contact: contact, channel: channel) { dismiss() }
        }
        .fullScreenCover(isPresented: $showMeet) {
            MeetView(contact: contact)
        }
        .fullScreenCover(isPresented: $showCodes) {
            SpokenCodeView(contact: contact)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                BackButton(fill: .white, foreground: .kenniInkFixed)
                Spacer()
                CircleButton(icon: "ellipsis", label: L("About %@", contact.displayName),
                             fill: .white, foreground: .kenniInkFixed, action: openPerson)
            }
            Spacer(minLength: 100)
            Text(L("How is %@ contacting you?", contact.displayName))
                .kenniHeading(40)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .leading)
        .background(alignment: .topTrailing) {
            SealView(key: contact.idKey, size: 370, color: contact.color.line, line: 0.6,
                     condition: contact.sealCondition)
                .offset(x: 70, y: -128)
        }
        .background(contact.color.base)
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !network.isOnline {
                NoteBox(icon: "wifi.slash",
                        text: L("You're offline. A spoken code works without internet."))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                     count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                ForEach(ConversationChannel.allCases, id: \.self) { item in
                    tile(item.icon, item.title) { channel = item }
                        .disabled(!network.isOnline)
                        .opacity(network.isOnline ? 1 : 0.45)
                }
                tile("person.2", L("Face to face")) { showMeet = true }
            }
            Text(L("%@ sees this too, so the answer only counts for this conversation.", contact.displayName))
                .kenniNote()
            Button(L("No internet? Use a spoken code")) { showCodes = true }
                .buttonStyle(network.isOnline ? .kenniSecondary : .kenniPrimary)
        }
        .padding(20)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Color.kenniGround)
    }

    private func tile(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .semibold))
                    .frame(height: 28)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Text(title)
                    .font(.kenni(19, .heavy))
                    .multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
            .background(Color.kenniFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

extension ConversationChannel: Identifiable {
    var id: String { rawValue }
}

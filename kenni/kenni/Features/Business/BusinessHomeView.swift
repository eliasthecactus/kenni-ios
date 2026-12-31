import SwiftUI

/// The whole app on a company phone: prove to a customer that it's really you.
struct BusinessHomeView: View {
    @Environment(BusinessCredentialStore.self) private var businessStore
    @Environment(AppLockManager.self) private var lock
    @Environment(\.scenePhase) private var scenePhase
    @State private var showPIN = false
    @State private var showOutbound = false
    @State private var editingAgent = false
    @State private var agentDraft = ""
    @State private var agentError: String?
    @State private var confirmLogout = false

    var body: some View {
        InkScreen {
            if let installation = businessStore.installation {
                VStack(alignment: .leading, spacing: 16) {
                    switch installation.status {
                    case .active: active(installation)
                    case .suspended: suspended(installation)
                    case .revoked: revoked(installation)
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showPIN) { BusinessPINView() }
        .fullScreenCover(isPresented: $showOutbound) { OutboundSendView() }
        .alert(L("Who is using this phone?"), isPresented: $editingAgent) {
            TextField(L("Your name"), text: $agentDraft)
            Button(L("Save")) { Task { await saveAgent() } }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Customers see this name next to your company."))
        }
        .task { await businessStore.refreshStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await businessStore.refreshStatus() } }
        }
        .confirmationDialog(L("Log out this company phone?"),
                            isPresented: $confirmLogout, titleVisibility: .visible) {
            Button(L("Log out"), role: .destructive) { businessStore.logout() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Its key will be deleted. To set it up again you need a new link from an administrator."))
        }
    }

    @ViewBuilder
    private func active(_ installation: BusinessInstallation) -> some View {
        BusinessLogo(business: installation.business).padding(.top, 12)
        Text(installation.business.name).kenniHeading(44)
        VStack(spacing: 0) {
            Button {
                agentDraft = installation.agentName ?? ""
                Task {
                    if await lock.authenticate(reason: L("Confirm to change the representative")) {
                        editingAgent = true
                    }
                }
            } label: {
                InkFact(L("Customers see"), installation.agentName ?? L("Set your name"))
                    .overlay(alignment: .trailing) {
                        Image(systemName: "pencil").font(.system(size: 17, weight: .bold))
                    }
            }
            .buttonStyle(.plain)
            InkFact(L("This phone"), installation.deviceLabel)
        }
        if let agentError {
            Text(agentError).font(.kenni(17, .semibold))
        }
        Spacer(minLength: 16)
        action(L("The customer called you"), L("Give them a one-time PIN. You'll see the moment they use it."),
               button: L("Create a PIN")) { showPIN = true }
        action(L("You're calling the customer"), L("Ask for their KENNI ID. Their phone then shows that it's really you."),
               button: L("Show them it's us")) { showOutbound = true }
        Button(L("Log out this phone")) { confirmLogout = true }
            .buttonStyle(.kenni(.plain(.white), height: 48))
    }

    private func action(_ title: String, _ text: String, button: String,
                        perform: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.kenni(21, .heavy))
            Text(text).kenniBody(17).foregroundStyle(InkFact.quiet)
            Button(button, action: perform)
                .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
        }
        .padding(18)
        .background(Color(hex: 0x2B2932), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder
    private func suspended(_ installation: BusinessInstallation) -> some View {
        BusinessLogo(business: installation.business).padding(.top, 12)
        Text(L("%@ is paused", installation.business.name)).kenniHeading(44)
        Text(L("KENNI has paused this company for now. This phone stays set up and works again as soon as the pause ends."))
            .kenniBody(20)
        Spacer(minLength: 20)
        Button(L("Check again")) { Task { await businessStore.refreshStatus() } }
            .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
    }

    @ViewBuilder
    private func revoked(_ installation: BusinessInstallation) -> some View {
        Text(L("This phone was switched off")).kenniHeading(44).padding(.top, 24)
        Text(L("It can no longer confirm anything for %@.", installation.business.name)).kenniBody(20)
        if let revokedAt = installation.revokedAt {
            Text("\(DateText.day(revokedAt)), \(DateText.time(revokedAt))")
                .kenniBody(17)
                .foregroundStyle(InkFact.quiet)
        }
        Spacer(minLength: 20)
        Button(L("Log out")) { confirmLogout = true }
            .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
    }

    private func saveAgent() async {
        do {
            try await businessStore.setAgentName(agentDraft)
            agentError = nil
        } catch {
            agentError = L("Couldn't save the name. Check your connection.")
        }
    }
}

/// A one-time PIN to read to a customer, and a sign when they've used it.
private struct BusinessPINView: View {
    @Environment(BusinessCredentialStore.self) private var businessStore
    @Environment(AppLockManager.self) private var lock
    @Environment(\.dismiss) private var dismiss
    @State private var issuedPIN: IssuedBusinessPIN?
    @State private var redeemedAt: Date?
    @State private var errorMessage: String?
    @State private var isWorking = false

    var body: some View {
        InkScreen {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    BackButton(fill: .white, foreground: .kenniInkFixed, isClose: true)
                    Spacer()
                }
                if let redeemedAt {
                    redeemed(at: redeemedAt)
                } else if let issuedPIN {
                    issued(issuedPIN)
                } else if let errorMessage {
                    Text(L("No PIN this time")).kenniHeading(42).padding(.top, 24)
                    Text(errorMessage).kenniBody(20)
                    Spacer(minLength: 20)
                    Button(L("Try again")) { Task { await issuePIN() } }
                        .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
                } else {
                    ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 160)
                    Spacer()
                }
            }
        }
        .task {
            if issuedPIN == nil, errorMessage == nil { await issuePIN() }
        }
        .task(id: issuedPIN) { await watchRedemption() }
        .sensoryFeedback(.success, trigger: redeemedAt) { _, new in new != nil }
    }

    @ViewBuilder
    private func issued(_ pin: IssuedBusinessPIN) -> some View {
        Text(L("Read this to the customer")).kenniHeading(42)
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = max(0, pin.expiresAt - Int(context.date.timeIntervalSince1970))
            VStack(alignment: .leading, spacing: 14) {
                Text(CodeFormat.grouped(pin.pin))
                    .font(.kenniMono(60))
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .foregroundStyle(Color.kenniInkFixed)
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .opacity(seconds > 0 ? 1 : 0.35)
                    .accessibilityLabel(Text(pin.pin.map(String.init).joined(separator: ", ")))
                Text(seconds > 0 ? L("%d seconds left", seconds) : L("This PIN has expired."))
                    .font(.kenni(20, .heavy))
                    .monospacedDigit()
            }
        }
        Text(L("They type it into KENNI and see your company. It works once.")).kenniBody(19)
        Spacer(minLength: 20)
        Button { Task { await issuePIN() } } label: {
            if isWorking { ProgressView().tint(.white) } else { Text(L("New PIN")) }
        }
        .buttonStyle(.kenni(.outlined(.white)))
        .disabled(isWorking)
    }

    @ViewBuilder
    private func redeemed(at date: Date) -> some View {
        Image(systemName: "checkmark")
            .font(.system(size: 52, weight: .bold))
            .foregroundStyle(Color.kenniInkFixed)
            .frame(width: 112, height: 112)
            .background(.white, in: Circle())
            .padding(.vertical, 24)
            .accessibilityHidden(true)
        Text(L("The customer knows it's you")).kenniHeading(46)
        Text(L("The PIN was used at %@. If the person you're talking to didn't just do that, someone else has it. End the call.",
               DateText.time(date)))
            .kenniBody(20)
        Spacer(minLength: 20)
        Button(L("Done")) { dismiss() }
            .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
    }

    private func issuePIN() async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        guard await lock.authenticate(reason: L("Confirm that you represent the company")) else {
            if issuedPIN == nil { errorMessage = L("You need to confirm that you represent the company.") }
            return
        }
        guard let client = businessStore.installation?.client else {
            errorMessage = L("This phone was switched off.")
            return
        }
        do {
            redeemedAt = nil
            issuedPIN = try await client.issueVerificationPIN()
        } catch {
            issuedPIN = nil
            switch (error as? APIError)?.statusCode {
            case 410:
                await businessStore.refreshStatus()
                errorMessage = L("This phone was switched off.")
            case 403:
                await businessStore.refreshStatus()
                errorMessage = L("Your company is paused right now.")
            default:
                errorMessage = L("Check your connection and try again.")
            }
        }
    }

    /// Polls while the PIN is live so the representative sees it being used.
    private func watchRedemption() async {
        guard let issuedPIN, let client = businessStore.installation?.client else { return }
        while !Task.isCancelled, redeemedAt == nil,
              Int(Date().timeIntervalSince1970) < issuedPIN.expiresAt + 5 {
            try? await Task.sleep(for: .seconds(2))
            if let status = try? await client.currentPINStatus(), status.status == "redeemed",
               let at = status.redeemedAt {
                redeemedAt = Date(timeIntervalSince1970: TimeInterval(at))
            }
        }
    }
}

/// Company to customer: "this is really us contacting you".
private struct OutboundSendView: View {
    @Environment(BusinessCredentialStore.self) private var businessStore
    @Environment(AppLockManager.self) private var lock
    @Environment(\.dismiss) private var dismiss
    @State private var customerID = ""
    @State private var sent: OutboundStatus?
    @State private var errorMessage: String?
    @State private var isWorking = false

    private var normalized: String {
        customerID.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    var body: some View {
        InkScreen {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    BackButton(fill: .white, foreground: .kenniInkFixed, isClose: true)
                    Spacer()
                }
                if let sent { result(sent) } else { form }
            }
        }
        .task(id: sent?.id) { await watch() }
        .sensoryFeedback(trigger: sent?.status) { _, new in
            switch new {
            case "confirmed": .success
            case "rejected": .error
            case "expired": .warning
            default: nil
            }
        }
    }

    @ViewBuilder
    private var form: some View {
        Text(L("Ask for the customer's KENNI ID")).kenniHeading(42)
        Text(L("They find it in KENNI under Companies. Their phone then shows your company and your name.")).kenniBody(19)
        TextField(L("Customer's KENNI ID"), text: $customerID,
                  prompt: Text(verbatim: "XXXX-XXXX-XXXX").foregroundStyle(Color(hex: 0x8A8792)))
            .font(.kenniMono(27))
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(.center)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .foregroundStyle(Color.kenniInkFixed)
            .padding(.horizontal, 12)
            .frame(minHeight: 76)
            .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .environment(\.colorScheme, .light)
        if let errorMessage {
            Text(errorMessage).kenniBody(18).bold()
        }
        Spacer(minLength: 20)
        Button { Task { await send() } } label: {
            if isWorking { ProgressView().tint(.kenniInkFixed) } else { Text(L("Show them it's us")) }
        }
        .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
        .disabled(normalized.count < 12 || isWorking)
    }

    @ViewBuilder
    private func result(_ status: OutboundStatus) -> some View {
        let (title, text) = switch status.status {
        case "confirmed":
            (L("The customer knows it's you"), L("They confirmed on their phone that you're talking."))
        case "rejected":
            (L("They say they're not talking to you"),
             L("Check the KENNI ID, and that you really have this customer on the line."))
        case "expired":
            (L("No answer"), L("The customer didn't react in time. You can send it again."))
        default:
            (L("Waiting for the customer"), L("Their phone is showing your company now."))
        }
        Text(title).kenniHeading(44).padding(.top, 40)
        Text(text).kenniBody(20)
        if status.status == "pending" { ProgressView().tint(.white).padding(.top, 8) }
        Spacer(minLength: 20)
        if status.status == "expired" || status.status == "rejected" {
            Button(L("Try again")) { sent = nil }
                .buttonStyle(.kenni(.outlined(.white)))
        }
        Button(L("Done")) { dismiss() }
            .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
    }

    private func send() async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        guard await lock.authenticate(reason: L("Confirm that you represent the company")),
              let client = businessStore.installation?.client else { return }
        do {
            sent = try await client.sendOutboundVerification(customerID: normalized)
            errorMessage = nil
        } catch {
            errorMessage = switch (error as? APIError)?.statusCode {
            case 404: L("Nobody with this KENNI ID can be reached. Check it with the customer.")
            case 429: L("Too many at once. Wait a moment and try again.")
            case 403: L("Your company is paused right now.")
            default: L("That didn't work. Check your connection and try again.")
            }
        }
    }

    private func watch() async {
        guard let id = sent?.id, let client = businessStore.installation?.client else { return }
        while !Task.isCancelled, sent?.status == "pending" {
            try? await Task.sleep(for: .seconds(2))
            if let status = try? await client.outboundStatus(id: id), sent?.id == id { sent = status }
        }
    }
}

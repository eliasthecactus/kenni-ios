import SwiftUI

struct BusinessHomeView: View {
    @Environment(BusinessCredentialStore.self) private var businessStore
    @Environment(AppLockManager.self) private var lock
    @Environment(\.scenePhase) private var scenePhase
    @State private var showConfirmation = false
    @State private var showOutbound = false
    @State private var editingAgent = false
    @State private var agentDraft = ""
    @State private var agentError: String?
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            Group {
                if let installation = businessStore.installation {
                    switch installation.status {
                    case .revoked: revokedView(installation)
                    case .suspended: suspendedView(installation)
                    case .active: activeView(installation)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.kenniBackground)
            .navigationTitle(L("Business mode"))
        }
        .tint(.kenniBlue)
        .sheet(isPresented: $showConfirmation) {
            BusinessConfirmCustomerView()
        }
        .sheet(isPresented: $showOutbound) {
            OutboundSendView()
        }
        .alert(L("Who is using this device?"), isPresented: $editingAgent) {
            TextField(L("Your name"), text: $agentDraft)
            Button(L("Save")) { Task { await saveAgent() } }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("Customers see this name next to your business when they check your PIN."))
        }
        .task { await businessStore.refreshStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await businessStore.refreshStatus() } }
        }
        .confirmationDialog(L("Log out this business device?"),
                            isPresented: $confirmLogout, titleVisibility: .visible) {
            Button(L("Log out"), role: .destructive) { businessStore.logout() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("The device credential will be deleted. A new admin invitation is required to enroll it again."))
        }
    }

    private func activeView(_ installation: BusinessInstallation) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                BusinessLogo(business: installation.business)
                    .padding(.top, 28)
                VStack(spacing: 8) {
                    Label(L("Active business device"), systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KenniGradient.cool)
                    Text(installation.business.name)
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                    Text(installation.deviceLabel)
                        .foregroundStyle(.secondary)
                }

                Button {
                    agentDraft = installation.agentName ?? ""
                    Task {
                        if await lock.authenticate(reason: L("Confirm to change the representative")) {
                            editingAgent = true
                        }
                    }
                } label: {
                    HStack {
                        Label(installation.agentName ?? L("Set your name"),
                              systemImage: "person.crop.circle.badge.checkmark")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(L("Representative"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(Color.kenniCard, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                if let agentError {
                    Text(agentError).font(.footnote).foregroundStyle(Color.kenniCoral)
                }

                GradientBorderCard {
                    VStack(spacing: 14) {
                        Label(L("The customer calls you"), systemImage: "person.text.rectangle.fill")
                            .font(.headline)
                        Text(L("Create a one-time PIN and give it to the customer. You'll see the moment they use it."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            showConfirmation = true
                        } label: {
                            Label(L("Create verification PIN"), systemImage: "number.square.fill")
                        }
                        .buttonStyle(KenniPrimaryButtonStyle())
                    }
                }

                GradientBorderCard {
                    VStack(spacing: 14) {
                        Label(L("You contact the customer"), systemImage: "phone.arrow.up.right.fill")
                            .font(.headline)
                        Text(L("Ask for their KENNI ID. Their phone then shows that it's really your business contacting them."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            showOutbound = true
                        } label: {
                            Label(L("Confirm to a customer"), systemImage: "checkmark.shield.fill")
                        }
                        .buttonStyle(KenniSecondaryButtonStyle())
                    }
                }

                Button(L("Log out business device")) { confirmLogout = true }
                    .buttonStyle(KenniSecondaryButtonStyle(foreground: .kenniCoral))
            }
            .padding(24)
        }
    }

    private func suspendedView(_ installation: BusinessInstallation) -> some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 76, weight: .semibold))
                .foregroundStyle(Color.kenniAmber)
                .accessibilityHidden(true)
            Text(L("%@ is paused", installation.business.name))
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text(L("KENNI has temporarily suspended this business. The device stays enrolled and works again as soon as the business is reactivated."))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button(L("Check again")) { Task { await businessStore.refreshStatus() } }
                .buttonStyle(KenniPrimaryButtonStyle())
        }
        .padding(24)
    }

    private func revokedView(_ installation: BusinessInstallation) -> some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "xmark.shield.fill")
                .font(.system(size: 76, weight: .semibold))
                .foregroundStyle(Color.kenniCoral)
                .accessibilityHidden(true)
            Text(L("This business device was revoked"))
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text(L("It can no longer create confirmations for %@.", installation.business.name))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let revokedAt = installation.revokedAt {
                Text(L("Revoked %@", revokedAt.formatted(date: .abbreviated, time: .shortened)))
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Button(L("Log out")) { confirmLogout = true }
                .buttonStyle(KenniPrimaryButtonStyle(fill: .kenniCoral, foreground: .white))
        }
        .padding(24)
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

struct BusinessLogo: View {
    let business: BusinessProfile

    var body: some View {
        AsyncImage(url: business.logoURL) { phase in
            if case .success(let image) = phase {
                image.resizable().scaledToFit()
            } else {
                Image(systemName: "building.2.fill")
                    .resizable().scaledToFit().padding(24)
                    .foregroundStyle(KenniGradient.cool)
            }
        }
        .frame(width: 112, height: 112)
        .background(Color.kenniCard,
                    in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
            .strokeBorder(KenniGradient.cool.opacity(0.6), lineWidth: 1.5))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityLabel(Text(L("%@ logo", business.name)))
    }
}

private struct BusinessConfirmCustomerView: View {
    @Environment(BusinessCredentialStore.self) private var businessStore
    @Environment(AppLockManager.self) private var lock
    @Environment(\.dismiss) private var dismiss
    @State private var issuedPIN: IssuedBusinessPIN?
    @State private var redeemedAt: Date?
    @State private var errorMessage: String?
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if let redeemedAt {
                    Spacer()
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 80, weight: .semibold))
                        .foregroundStyle(KenniGradient.cool)
                        .bounceOnAppear()
                        .accessibilityHidden(true)
                    Text(L("The customer checked your PIN"))
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(L("Used at %@. If the person you're talking to didn't just do that, someone else has your PIN — end the call.",
                           redeemedAt.formatted(date: .omitted, time: .standard)))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Spacer()
                    Button(L("Done")) { dismiss() }
                        .buttonStyle(KenniPrimaryButtonStyle())
                } else if let issuedPIN {
                    OnboardingHeader(
                        systemImage: "number.square.fill",
                        title: L("Give this PIN to the customer"),
                        subtitle: L("The customer enters it in KENNI to see your verified business profile."),
                        gradient: KenniGradient.cool)

                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let seconds = max(
                            0, issuedPIN.expiresAt - Int(context.date.timeIntervalSince1970))
                        VStack(spacing: 14) {
                            Text(formatted(issuedPIN.pin))
                                .font(.system(.largeTitle, design: .monospaced, weight: .bold))
                                .tracking(5)
                                .minimumScaleFactor(0.7)
                                .lineLimit(1)
                                .textSelection(.enabled)
                                .accessibilityLabel(Text(issuedPIN.pin.map(String.init).joined(separator: ", ")))
                            if seconds > 0 {
                                Label(L("%@ seconds remaining", String(seconds)),
                                      systemImage: "timer")
                                    .foregroundStyle(.secondary)
                            } else {
                                Label(L("This PIN has expired."),
                                      systemImage: "exclamationmark.circle.fill")
                                    .foregroundStyle(Color.kenniCoral)
                            }
                        }
                    }

                    Text(L("The PIN works once. Creating a new PIN immediately invalidates this one."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button {
                        Task { await issuePIN() }
                    } label: {
                        if isWorking { ProgressView().tint(.kenniInk) }
                        else { Text(L("Create new PIN")) }
                    }
                    .buttonStyle(KenniSecondaryButtonStyle())
                    .disabled(isWorking)
                } else if isWorking {
                    Spacer()
                    ProgressView()
                    Text(L("Creating verification PIN…"))
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Spacer()
                    Image(systemName: "number.square.fill")
                        .font(.system(size: 72, weight: .semibold))
                        .foregroundStyle(KenniGradient.cool)
                        .accessibilityHidden(true)
                    Text(L("Could not create a verification PIN"))
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    Spacer()
                    Button(L("Try again")) { Task { await issuePIN() } }
                        .buttonStyle(KenniPrimaryButtonStyle())
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.kenniBackground)
            .navigationTitle(L("Verify business"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
        .tint(.kenniBlue)
        .task {
            if issuedPIN == nil, errorMessage == nil {
                await issuePIN()
            }
        }
        .task(id: issuedPIN) { await watchRedemption() }
    }

    @MainActor
    private func issuePIN() async {
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        guard await lock.authenticate(reason: L("Confirm that you represent the business")) else {
            errorMessage = L("Confirmation cancelled.")
            return
        }
        guard let client = businessStore.installation?.client else {
            errorMessage = L("This business device is no longer active.")
            return
        }
        do {
            redeemedAt = nil
            issuedPIN = try await client.issueVerificationPIN()
        } catch APIError.http(410, _) {
            await businessStore.refreshStatus()
            errorMessage = L("This business device has been revoked.")
        } catch APIError.http(403, _) {
            await businessStore.refreshStatus()
            errorMessage = L("This business is currently suspended.")
        } catch {
            errorMessage = L("Could not create a verification PIN. Check your connection.")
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

    private func formatted(_ pin: String) -> String {
        guard pin.count == 6 else { return pin }
        return "\(pin.prefix(3)) \(pin.suffix(3))"
    }
}

/// Business → customer: "this is really us contacting you".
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
        NavigationStack {
            VStack(spacing: 22) {
                if let sent {
                    statusView(sent)
                } else {
                    OnboardingHeader(
                        systemImage: "phone.arrow.up.right.fill",
                        title: L("Confirm to a customer"),
                        subtitle: L("The customer finds their KENNI ID in KENNI → Settings. Their phone will show your business and your name."),
                        gradient: KenniGradient.cool)
                    TextField("XXXX-XXXX-XXXX", text: $customerID)
                        .font(.system(.title2, design: .monospaced, weight: .bold))
                        .multilineTextAlignment(.center)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .padding(14)
                        .background(Color.kenniCard, in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityLabel(Text(L("Customer's KENNI ID")))
                    if let errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(Color.kenniCoral)
                    }
                    Spacer()
                    Button {
                        Task { await send() }
                    } label: {
                        if isWorking { ProgressView().tint(.kenniInk) } else { Text(L("Send confirmation")) }
                    }
                    .buttonStyle(KenniPrimaryButtonStyle(isEnabled: normalized.count >= 12 && !isWorking))
                    .disabled(normalized.count < 12 || isWorking)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.kenniBackground)
            .navigationTitle(L("Confirm to a customer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(L("Done")) { dismiss() } }
            }
        }
        .tint(.kenniBlue)
        .task(id: sent?.id) { await watch() }
    }

    @ViewBuilder
    private func statusView(_ status: OutboundStatus) -> some View {
        Spacer()
        switch status.status {
        case "confirmed":
            resultIcon("checkmark.seal.fill", AnyShapeStyle(KenniGradient.cool))
            Text(L("The customer confirmed")).font(.title2.bold())
            Text(L("They see that it's really your business contacting them."))
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
        case "rejected":
            resultIcon("exclamationmark.octagon.fill", AnyShapeStyle(Color.kenniCoral))
            Text(L("The customer doesn't know this contact")).font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(L("Check that you have the right KENNI ID and that you are really talking to this customer."))
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
        case "expired":
            resultIcon("clock.badge.xmark", AnyShapeStyle(Color.kenniAmber))
            Text(L("No answer")).font(.title2.bold())
        default:
            ProgressView()
            Text(L("Waiting for the customer to confirm on their phone…"))
                .font(.headline).multilineTextAlignment(.center)
        }
        Spacer()
    }

    private func resultIcon(_ name: String, _ style: AnyShapeStyle) -> some View {
        Image(systemName: name)
            .font(.system(size: 72, weight: .semibold))
            .foregroundStyle(style)
            .accessibilityHidden(true)
    }

    private func send() async {
        guard await lock.authenticate(reason: L("Confirm that you represent the business")),
              let client = businessStore.installation?.client else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            sent = try await client.sendOutboundVerification(customerID: normalized)
            errorMessage = nil
        } catch APIError.http(404, _) {
            errorMessage = L("No KENNI user with this ID can be reached. Check the ID with the customer.")
        } catch APIError.http(429, _) {
            errorMessage = L("Too many confirmations. Wait a moment and try again.")
        } catch APIError.http(403, _) {
            errorMessage = L("This business is currently suspended.")
        } catch {
            errorMessage = L("The confirmation couldn't be sent. Check your connection.")
        }
    }

    private func watch() async {
        guard let id = sent?.id, let client = businessStore.installation?.client else { return }
        while !Task.isCancelled, sent?.status == "pending" {
            try? await Task.sleep(for: .seconds(2))
            if let status = try? await client.outboundStatus(id: id) { sent = status }
        }
    }
}

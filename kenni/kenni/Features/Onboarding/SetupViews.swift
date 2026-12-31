import SwiftUI
import UserNotifications
import SwiftData
import LocalAuthentication
import UIKit

// MARK: - App lock setup

struct LockSetupView: View {
    @Environment(OnboardingModel.self) private var model
    @Environment(AppLockManager.self) private var lock
    @State private var usePIN = false

    var body: some View {
        if usePIN || !lock.deviceAuthAvailable {
            SetupPage(title: L("Choose a 6-digit PIN"),
                      text: L("KENNI asks for it before anything is confirmed in your name.")) {
                NewPINForm { pin in
                    try lock.setPIN(pin)
                    model.lockConfigured()
                }
            } buttons: {
                if lock.deviceAuthAvailable {
                    Button(L("Use %@ instead", lock.deviceAuthName)) { usePIN = false }
                        .buttonStyle(.kenniText)
                }
            }
        } else {
            SetupPage(title: L("Only you can say it's you"),
                      text: L("KENNI asks for %@ before anything is confirmed in your name.", lock.deviceAuthName)) {
                Image(systemName: lock.biometryType == .touchID ? "touchid" : "faceid")
                    .font(.system(size: 110, weight: .light))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 50)
                    .accessibilityHidden(true)
            } buttons: {
                Button(L("Use %@", lock.deviceAuthName)) {
                    Task {
                        if await lock.unlockWithDeviceAuth(reason: L("Protect KENNI")) {
                            lock.method = .deviceAuth
                            model.lockConfigured()
                        }
                    }
                }
                .buttonStyle(.kenniPrimary)
                Button(L("Use a KENNI PIN instead")) { usePIN = true }
                    .buttonStyle(.kenniText)
            }
        }
    }
}

extension AppLockManager {
    /// What the phone itself offers, by name.
    var deviceAuthName: String {
        switch biometryType {
        case .faceID: L("Face ID")
        case .touchID: L("Touch ID")
        default: L("the phone's passcode")
        }
    }
}

/// Two fields for a new PIN, in the setup and in the settings.
struct NewPINForm: View {
    let save: (String) throws -> Void
    @State private var pin = ""
    @State private var repeated = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("New PIN")).font(.kenni(19, .heavy))
            PINField(label: L("New PIN"), pin: $pin)
            Text(L("Once more")).font(.kenni(19, .heavy))
            PINField(label: L("Once more"), pin: $repeated)
            if let error {
                Text(error).font(.kenni(17, .semibold)).foregroundStyle(Color.kenniDanger)
            }
            Button(L("Set PIN")) {
                guard pin == repeated else {
                    error = L("The PINs don't match.")
                    repeated = ""
                    return
                }
                do { try save(pin) } catch { self.error = L("Couldn't save the PIN. Please try again.") }
            }
            .buttonStyle(.kenniPrimary)
            .disabled(pin.count != 6 || repeated.count != 6)
            .padding(.top, 8)
        }
    }
}

// MARK: - Profile

struct ProfileSetupView: View {
    @Environment(OnboardingModel.self) private var model

    private var isEmpty: Bool { model.name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        @Bindable var model = model
        SetupPage(title: L("What should people call you?"),
                  text: L("Only the people you exchange seals with see your name. The server never does.")) {
            NameField(name: $model.name)
        } buttons: {
            Button(L("Continue")) { model.profileDone() }
                .buttonStyle(.kenniPrimary)
                .disabled(isEmpty)
        }
    }
}

struct NameField: View {
    @Binding var name: String

    var body: some View {
        TextField(L("Your name"), text: $name)
            .font(.kenni(24, .semibold))
            .textContentType(.name)
            .submitLabel(.done)
            .padding(.horizontal, 18)
            .frame(minHeight: 66)
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.kenniInk, lineWidth: 2)
            }
    }
}

// MARK: - Notifications

struct NotificationsView: View {
    @Environment(OnboardingModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var status: UNAuthorizationStatus = .notDetermined

    var body: some View {
        SetupPage(title: L("Let KENNI knock"),
                  text: L("When someone checks that it's really you, they're waiting. A notification is the only way to reach you in time.")) {
            // iOS only shows the system prompt once ever. If it was denied before,
            // explain that it now has to be switched on in Settings.
            if status == .denied {
                NoteBox(icon: "bell.slash.fill",
                        text: L("Notifications are turned off for KENNI. Turn them on in the iPhone's settings."))
            }
            Image(systemName: "bell")
                .font(.system(size: 100, weight: .light))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 50)
                .accessibilityHidden(true)
        } buttons: {
            Button(primaryTitle) { primaryAction() }
                .buttonStyle(.kenniPrimary)
            if !isGranted {
                Button(L("Not now")) { model.notificationsDone() }
                    .buttonStyle(.kenniText)
            }
        }
        .task { await refreshStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshStatus() } }
        }
    }

    private var isGranted: Bool {
        status == .authorized || status == .provisional || status == .ephemeral
    }

    private var primaryTitle: String {
        if isGranted { return L("Continue") }
        if status == .denied { return L("Open settings") }
        return L("Allow notifications")
    }

    private func primaryAction() {
        if isGranted {
            model.notificationsDone()
            return
        }
        if status == .denied {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
            return // they'll return; status refreshes and the button becomes Continue
        }
        Task {
            let granted = (try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            if granted { UIApplication.shared.registerForRemoteNotifications() }
            model.notificationsDone()
        }
    }

    private func refreshStatus() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}

// MARK: - Done

/// The reveal: this is your seal.
struct DoneView: View {
    @Environment(OnboardingModel.self) private var model
    @Environment(IdentityStore.self) private var identityStore
    @Environment(AppLockManager.self) private var lock
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    @State private var saveError = false
    @State private var people: PeopleState = .idle

    private enum PeopleState: Equatable { case idle, loading, restored(Int), failed }

    var body: some View {
        FloodScreen(color: PersonColor.own.base) {
            VStack(alignment: .leading, spacing: 14) {
                if let identity = model.draft {
                    FittingSeal(size: 340) {
                        SealView(key: identity.publicKey, size: $0, color: .white, line: 0.7)
                            .rotationEffect(.degrees(isShown || reduceMotion ? 0 : -90))
                            .scaleEffect(isShown || reduceMotion ? 1 : 0.6)
                            .opacity(isShown ? 1 : 0)
                    }
                    .padding(.vertical, 24)
                }
                Text(L("This is your seal, %@", model.name.trimmingCharacters(in: .whitespaces)))
                    .kenniHeading(46)
                Text(model.isRestore
                     ? L("The same as before. Everyone who has it still recognises you.")
                     : L("It's drawn from your key, and nobody else has that. Next, meet someone you trust and scan each other."))
                    .kenniBody(20)
                peopleLine
                Spacer(minLength: 20)
                if saveError {
                    Text(L("Something went wrong while saving. Please try again."))
                        .font(.kenni(18, .semibold))
                }
                if people == .failed {
                    Button(L("Try again")) { Task { await restorePeople() } }
                        .buttonStyle(.kenni(.outlined(.white)))
                }
                Button(L("Start")) { finish() }
                    .buttonStyle(.kenni(.filled(.white, text: .kenniInkFixed)))
                    .disabled(people == .loading)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        .task {
            withAnimation(.spring(duration: 1.1, bounce: 0.2)) { isShown = true }
            await restorePeople()
        }
    }

    @ViewBuilder
    private var peopleLine: some View {
        switch people {
        case .idle: EmptyView()
        case .loading:
            HStack(spacing: 10) {
                ProgressView().tint(.white)
                Text(L("Looking for your people")).font(.kenni(18, .semibold))
            }
        case .restored(let count):
            Text(count == 1 ? L("1 person is back.") : L("%d people are back.", count))
                .font(.kenni(20, .heavy))
        case .failed:
            Text(L("Your people couldn't be loaded. You can also do it later: turn on the contact backup in the settings."))
                .kenniBody(18)
        }
    }

    private func restorePeople() async {
        guard model.isRestore, model.contactBackup, let identity = model.draft,
              people == .idle || people == .failed else { return }
        people = .loading
        people = switch await RelaySync.shared.restoreBackup(identity: identity) {
        case .restored(let count): .restored(count)
        case .none: .idle
        case .failed: .failed
        }
    }

    private func finish() {
        guard let identity = model.draft else { return }
        let trimmed = model.name.trimmingCharacters(in: .whitespaces)
        do {
            // Upsert: a soft reset can leave an old profile behind.
            if let existing = try modelContext.fetch(FetchDescriptor<UserProfile>()).first {
                existing.name = trimmed
            } else {
                modelContext.insert(UserProfile(name: trimmed))
            }
            try modelContext.save()
            // After a failed restore the backup stays off, so the copy on the
            // server isn't touched before it was read.
            if !model.contactBackup {
                RelaySync.shared.dismissBackupOffer()
            } else if people != .failed {
                RelaySync.shared.markBackupEnabled()
            }
            // Freshly set up: don't slam the lock screen in their face.
            lock.isLocked = false
            try identityStore.adopt(identity, name: trimmed, iCloudBackup: model.iCloudBackup)
        } catch {
            saveError = true
        }
    }
}

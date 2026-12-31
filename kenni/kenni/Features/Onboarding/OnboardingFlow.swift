import SwiftUI

struct OnboardingFlow: View {
    @State private var model = OnboardingModel()
    @State private var showBusinessQuestion = false
    @State private var showBusinessSetup = false

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.path) {
            WelcomeView()
                .navigationDestination(for: OnboardingStep.self) { step in
                    switch step {
                    case .story: StoryView()
                    case .backup: BackupChoiceView()
                    case .phrase: RecoveryPhraseView()
                    case .confirmPhrase: PhraseConfirmView()
                    case .restore: RestoreView()
                    case .lockSetup: LockSetupView()
                    case .profile: ProfileSetupView()
                    case .notifications: NotificationsView()
                    case .done: DoneView()
                    }
                }
        }
        .onReceive(NotificationCenter.default.publisher(for: .kenniDeviceDidShake)) { _ in
            showBusinessQuestion = true
        }
        .accessibilityAction(named: Text(L("Set up a company phone"))) {
            showBusinessQuestion = true
        }
        .confirmationDialog(
            L("Set up this phone for a company?"),
            isPresented: $showBusinessQuestion,
            titleVisibility: .visible
        ) {
            Button(L("Continue")) { showBusinessSetup = true }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("You'll need the one-time code or link from a KENNI administrator."))
        }
        .fullScreenCover(isPresented: $showBusinessSetup) {
            BusinessEnrollmentView { showBusinessSetup = false }
        }
        .environment(model)
    }
}

/// The frame of every setup step: back, a big sentence, content, buttons below.
struct SetupPage<Content: View, Buttons: View>: View {
    let title: String
    var text: String?
    var canGoBack = true
    @ViewBuilder var content: Content
    @ViewBuilder var buttons: Buttons

    var body: some View {
        FillingScroll {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    if canGoBack { BackButton() }
                    Spacer()
                }
                .frame(minHeight: 44)
                Text(title).kenniHeading(40)
                if let text { Text(text).kenniNote(19) }
                content
                Spacer(minLength: 16)
                buttons
            }
        }
        .kenniScreen()
        .navigationBarBackButtonHidden(!canGoBack)
    }
}

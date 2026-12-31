import SwiftUI

/// Hidden diagnostics screen, reached by tapping the Settings "Version" row
/// seven times. Shows only data that lives on this device already — its own
/// public key (the same value the relay stores as `key_id`), its APNs token,
/// and the last registration result. Nothing here comes from the server.
struct DebugInfoView: View {
    @Environment(IdentityStore.self) private var identityStore
    @State private var manualResult: String?
    @State private var registering = false

    var body: some View {
        List {
            Section {
                field("Fingerprint", identityStore.identity?.fingerprint ?? "none")
                field("Key ID",
                      identityStore.identity?.idString ?? "none")
            } header: {
                Text("Identity")
            } footer: {
                Text("The fingerprint is a hash of the Key ID")
            }

            Section("Push") {
                field("APNs token", PushDebug.token ?? "not received yet")
                field("APNs environment", apnsEnvironment)
                field("Last registration", PushDebug.status ?? "never")
                field("Server", APIClient.baseURL.absoluteString)
            }

            Section {
                Button {
                    Task { await reRegister() }
                } label: {
                    HStack {
                        Label("Re-register this device", systemImage: "arrow.clockwise")
                        if registering {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(registering)
                if let manualResult {
                    Text(manualResult)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Debug")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Read from the provisioning profile (see `APNSEnvironment`); the relay
    /// sends this device's pushes to the matching APNs endpoint.
    private var apnsEnvironment: String { APNSEnvironment.current }

    /// Long-press any value to copy it.
    @ViewBuilder private func field(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }

    private func reRegister() async {
        guard identityStore.identity != nil else {
            manualResult = "No identity on this device yet."
            return
        }
        guard PushDebug.token != nil else {
            manualResult = "No APNs token yet. Grant notification permission first."
            return
        }
        registering = true
        defer { registering = false }
        await RelaySync.shared.registerDevice()
        manualResult = PushDebug.status
    }
}

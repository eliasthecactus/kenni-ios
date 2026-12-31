# kenni-ios

KENNI iOS app — know who's really there.

Cryptographic identity verification for the internet age: exchange keys with people you know
(QR in person or link), then verify with one tap that whoever you're talking to — on a call,
in a chat, anywhere — is really them. Via a signed push confirmation, or fully offline with
spoken challenge codes.

- **Stack:** Swift, SwiftUI, iOS 17+, SwiftData, CryptoKit, VisionKit, ActivityKit. No third-party packages.
- **Targets:** `kenni` (app), `KenniWidgets` (Live Activity for running live checks), tests.
- **Languages:** English, German, French, Italian, Spanish.
- **Project:** `kenni/kenni.xcodeproj`
- **Server:** app 2.0 needs the `kenni-api` version with `/v1/backup` and contact tokens.
  Deploy the server first; it keeps working with app 1.x.

## Related

| Repo / site | Purpose | Deployed at |
|---|---|---|
| `kenni-api` | Push relay, business directory and admin portal (Vapor) | https://kenniapi.benavo.ch |
| benavo.ch | Landing, Universal Links (AASA), `/x` exchange page, privacy | https://benavo.ch/apps/kenni |

Security notes: [`SECURITY.md`](SECURITY.md).

## Features

- **Seals:** every key draws its own guilloche pattern. A contact added by link only has
  the rim; the seal is completed when both phones scan each other in person.
- **Contacts:** exchange signed identity cards by QR or link; warnings when a new key
  arrives under a name you already have; your own nickname per contact.
- **Live check:** a signed "is it really you?" to the contact's phone, for a phone call, a
  message or a video call. The answer only counts for that kind of conversation. While
  waiting, a Live Activity shows the countdown on the lock screen and in the Dynamic Island.
- **Spoken codes** and **in-person checks** without any network.
- **Contact backup** (optional): encrypted with your own key and stored on the relay. The
  12 words bring back the seal and the people.
- **Scam alert:** a denied or invalid answer opens a full-screen "hang up now" warning.
- **Family:** mark family contacts, let chosen contacts get an (end-to-end encrypted)
  alert when one of your checks fails, and **simple mode** — bigger text, one tap per
  person — for parents and grandparents.
- **Businesses:** check a representative's one-time PIN (with their name), or receive
  an outbound confirmation when an approved business contacts you by your KENNI ID.
  Business devices see when their PIN is used and can confirm themselves to customers.

### Managed (MDM) business devices

Push these keys as the app's managed configuration and the device enrolls itself:

| Key | Value |
|---|---|
| `kenniBusinessEnrollment` | The `kenni://business/enroll?token=…` link from the admin portal |
| `kenniAgentName` | Optional: the representative name shown to customers |

## Tests

```sh
xcodebuild test -project kenni/kenni.xcodeproj -scheme kenni \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

`kenniTests` covers the crypto, the seals and the translations (every text in all five
languages). `kenniUITests` walks through setup, lock and navigation; it erases the app in
the Simulator first. The backup test needs a running relay and is skipped without one:
prefix the command with `TEST_RUNNER_KENNI_API=http://127.0.0.1:8080`.

Debug builds can open any screen with sample people: `--demo --screen <name>`, see
[`DemoMode.swift`](kenni/kenni/Core/DemoMode.swift).

## Releases

Push a version tag and GitHub Actions builds the iOS app and publishes an installable
`.ipa` to a GitHub Release:

```sh
git tag v1.0.2 && git push origin v1.0.2
```

The workflow (`.github/workflows/release-ipa.yml`) runs on a `macos-26` runner,

- builds kenni in `Release` for `generic/platform=iOS`,
- applies the tag version (`v1.0.2` → `1.0.2`) to the package,
- signs it with the team's Apple Development identity (development
  distribution, `debugging`) — installable on devices registered to the
  team, and
- creates a release named `kenni 1.0.2` with `kenni-1.0.2.ipa` attached.
  Versions containing a `-` (e.g. `v1.0.2-rc1`) are marked as pre-releases.

### One-time signing setup

iOS sideloading requires Apple's signing identity, which lives in your Apple
Developer account, **not** in the repo. The workflow imports it from four
[repository secrets](https://docs.github.com/actions/security-for-github-actions/security-guides/using-secrets-in-github-actions):

| Secret | Contents |
|---|---|
| `BUILD_CERTIFICATE_BASE64` | Your signing certificate, `base64 -i cert.p12 \| pbcopy` |
| `P12_PASSWORD` | Password of that `.p12` |
| `BUILD_PROVISION_PROFILE_BASE64` | Your provisioning profile, `base64`'d `.mobileprovision` |
| `WIDGETS_PROVISION_PROFILE_BASE64` | Same, for the Live Activity extension `ch.benavo.kenni.Widgets` |
| `KEYCHAIN_PASSWORD` | Any random string; guards the runner's throwaway keychain |

Export both from Xcode → **Settings → Accounts** → your team, then add the secrets
above. Steps mirror the
[GitHub guide for signing Xcode applications on macOS runners](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications).

> The runner signs with the imported certificate only. Your locally configured
> cloud-managed identity alone is not available to the workflow; the exports above
> are required for CI builds.

# Security model — KENNI iOS

KENNI verifies that a contact is really who they claim to be, using keys that
never leave the device. This document is the short version; the crypto lives in
[`Core/Crypto`](kenni/kenni/Core/Crypto).

## Identity & keys

- The identity is 128 bits of `SecRandomCopyBytes` entropy, shown to the user as
  a 12-word **BIP39** phrase (implemented in-app, no dependency).
- Keys are derived deterministically with **HKDF-SHA256**:
  - Ed25519 signing key — the identity; signs verification requests/answers,
    challenge responses, identity bundles, and API requests.
  - X25519 key-agreement key — pairwise secrets with contacts.
  - A symmetric key for the optional encrypted backup.
- The phrase alone restores everything, fully offline.
- Fingerprints are 100 bits (`XXXX-XXXX-XXXX-XXXX-XXXX`); the first three groups are
  the "KENNI ID" a customer reads to a business.

## Storage & app lock

- The seed lives in the **Keychain**, `WhenUnlockedThisDeviceOnly`. An optional
  synchronizable copy (`WhenUnlocked`) enables iCloud Keychain backup — the
  choice is made during onboarding, **before** anything is written. Writes update
  the item in place; the seed is never deleted and re-added.
- Pairwise secrets are derived on demand from the keys and never stored, so they
  don't end up in device backups.
- App lock uses `LAContext` (Face ID / Touch ID / device passcode). Where the
  device has none, a 6-digit PIN is stored as **PBKDF2-HMAC-SHA256** (210k
  iterations, per-PIN salt), compared in constant time, with backoff after five
  wrong attempts.
- Everything done in the user's name asks again with the configured method:
  signing answers, showing the recovery phrase, changing the lock or the backup,
  resetting, and restoring an identity from the Keychain chooser.
- Nothing opens on top of the lock screen (incoming requests, links, alerts wait),
  and a cover hides the app in the app switcher.

## Trust model

- Contacts are exchanged **directly** (QR in person, or a link). The server never
  introduces identities. A new key under a name you already have triggers a
  warning and has to be added under a different name.
- Every verification signature is checked **on-device against the stored public
  key** from that exchange — never against anything the server says. A compromised
  server cannot forge a contact or a confirmation; Live Activity updates from the
  server only say "answered", the verdict is computed in the app.
- Online verification uses single-use nonces; the relay enforces the 90 s expiry
  with its own clock.
- Questions and answers are signed together with both keys and the kind of contact
  (phone, message, video), so an answer can't be reused for another conversation.
  KENNI 1.x answers without this are accepted until a contact has used the new format
  once; after that the old format counts as a failed check.
- In person, both phones scan each other and sign the other's nonce and key. A
  photographed or forwarded QR code proves nothing and doesn't complete a seal.
- Offline codes are `HMAC(pairwise secret, context ‖ responder key ‖ challenge)`.
  Binding the responder's key means a challenge read back to its owner never
  produces the reply expected from the other person, so codes can't be reflected.
- Family alerts are sealed with ChaCha20-Poly1305 under a key derived from the
  pairwise secret; the relay can't read whom they are about.
- A business PIN proves that an approved business device issued it. It can be
  relayed by someone on a second call, so the app shows the representative's name
  and tells the customer to trust it only on calls they placed themselves.

## What leaves the device

- To the API: your public key, an APNs token (and its environment), signed
  requests (host-bound, single-use nonce), and opaque **signed** envelopes.
  Never names, photos, contacts, or private keys.
- Contact tokens: hashes of a value only you and one contact can derive. The relay uses
  them to turn away questions and alerts from strangers. It can't tell whom a token belongs
  to; the list is padded to a power of two (at least 16), so it learns only roughly how
  many contacts you have.
- The optional contact backup: encrypted on the phone with a key derived from the seed. The
  relay sees its size and when it changed, not what is in it.
- Profile data (name, photo) is shared only peer-to-peer during key exchange.
- "Erase everything" also asks the relay to delete all it holds for your keys.

## Reporting

Found a problem? Email **kenni@benavo.ch** rather than opening a public issue.

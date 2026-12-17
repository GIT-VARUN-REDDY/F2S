# Pairzee Android release gates

Do not call a QA APK a release candidate. GitHub's regular QA job uses a test
signing key, a local backend, and no Firebase app configuration. A release
candidate needs the official signing identity, an incremented build number,
the intended API, and Firebase app configuration that matches that API.

| Gate | Evidence before release |
| --- | --- |
| Chat delivery | On isolated accounts, send while the other account is offline, then reconnect and retrieve exactly one copy. Close and reopen chat, retry after a timeout, test exit/unpair and account deletion. Decide and document retention before enabling server-side history. |
| Push and calling | With the Firebase-enabled build on two real phones, verify visible calls, locked/background/swiped-away receiving phone, a hidden browser connected to the same account, and a visible app that shows the ring without a duplicate push. Confirm caller cancellation, expiry, DND, notification permission denied, and tap-to-answer. Cross Wi-Fi and mobile data, verify two-way audio/video, and record connect times. |
| Pair Space | On two accounts, accept a pairing and play all eight games, check rematch scores and cold reconnect, then Draw an edit while the other phone reconnects. Both clients must recover the same board. |
| Watch Together | Confirm actual picture and sound using an embeddable YouTube video on both phones. Verify play, pause, seek and recovery after backgrounding on either phone. Confirm a blocked video has a usable error. |
| Account life cycle | Exercise Google and email sign-in, email verification, refresh, reset, logout, token removal, account deletion and privacy settings with test accounts. |
| Signing and updates | Verify the candidate's signer against the public release, the higher version code and an in-place update preserving sign-in. Test failed version checks and rollback/recovery. Never uninstall a live copy just to fit a debug build. |
| Release and observability | Match API and APK revisions and verify isolation from production during tests. Record artifact hash, backend revision, pass/fail evidence and rollback instructions before deploying. |

Use [the Android QA guide](ANDROID_QA.md) for staging setup. Do not copy
Firebase service account contents or signing secrets into Git or chat.

## Offline text preview

For disposable, non-production QA only, run the API with
`CHAT_DELIVERY_PREVIEW=true`. The API refuses to start with this flag in
production. The preview stores text for up to 24 hours, excludes expired or
deleted messages from reads, suppresses duplicate sends with the same client
message ID, and clears stored messages on unpair/account deletion. Media and
reactions do not gain offline delivery in this preview. With server storage
off, sends to a disconnected partner fail explicitly instead of saying the
message was sent. No persistent chat storage is enabled by default.

### Release signer check

Release packaging now requires the existing official keystore and alias in
the local signing configuration. It rejects missing configuration and a
certificate that doesn't match the public Android app. Test APKs do not use
that key. Do not copy release signing material to the review branch or to QA.

A correct signer alone does not publish an update: increment the Android
version code, install over the public build on a dedicated test device, and
verify the successful in-app update check and first launch. A failed
check must say it could not verify an update, not that the app is current.

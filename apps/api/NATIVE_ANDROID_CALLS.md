# Native Android call rollout

This candidate keeps the production database, accounts, chat and game push behavior. It does not enable new delivery by default. The regular Android app uses its existing app ID and opts in per authenticated Firebase installation with `nativeCallUi: 2`. Version 1, older apps and all excluded accounts keep ordinary call notifications.

To test with a consenting pair, set `ENABLE_NATIVE_ANDROID_CALL_V2=true` and set `NATIVE_ANDROID_CALL_V2_ACCOUNT_IDS` to just the paired test account IDs. Both checks are required. Keep IDs in service settings, not source, URLs, or chat. Do not deploy the isolated QA service to production. Remove the account allowance or set the switch false to restore ordinary call alerts immediately on the next configuration deploy.

Confirm closed/locked and unlocked incoming calls, normal/vibrate/DND, answer/decline, cancellation and rapid redial; verify no duplicate or stale cards. Compare chat and game invites on an older device and on the canary. Confirm two-way audio after Home and a Recents swipe. Do not claim physical verification or promote stable based on unit or emulator tests.

Only after verifying the signed app on the consenting pair may the product enable `NATIVE_ANDROID_CALL_V2_ALLOW_ALL_ENROLLED=true`. The existing global switch must also be true, and the actual device must have registered Android transport v2. With either rollout toggle removed, the standard alert is retained outside the canary. Older clients, ordinary chat/game pushes, and iOS are not opted into native call alerts.

# Native incoming-call presentation prototype

The Android presentation and verified push parser here are not wired into the released app. Do not advertise this draft as a working background call feature. Backend transport is the separate F2S PR #21.

The prototype builds an OS CallStyle card on API 31+, with native Answer/Decline controls, optional lock-screen full-screen intent, a per-call stable notification tag, and a bounded deadline. Older supported Android falls back to an actionable call notification. Android decides how long a heads-up stays expanded; a card should stay actionable during the live ring. True Silent and DND remain controlled by the phone. No overlay permission is needed. Android 24/25 must get an explicit local cancellation alarm because they lack notification timeout; validate looped ringtone and Vibrate with real hardware before enabling.

Integration gate: use the FlutterFire background callback and an auto-registered native bridge, store only the active session's account/pair scope and a bounded set of canceled IDs, clear on sign-out, and do not set nativeCallUi on registration until ready. Answer/Decline intents must be immutable, uniquely scoped to the exact call, and revalidate it over authenticated live signaling before changing call state. Cold start must recover a still-ringing call; cancellation and terminal events must clear the matching alert and UI even if the receiver never opens Pairzee. Do not show camera/mic prompts until Answer. No change to beta.4 or existing notifications.

Verification here: Android API 36 compile plus JVM deadline, expiry, account, pair, message-type, and identifier assertions; not a full Flutter build, Android notification test, or real-phone result.

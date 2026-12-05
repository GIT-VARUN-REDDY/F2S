# Native Android call trial

This Android draft includes a registered Flutter bridge, native call card and lock-screen controls. Native calls are off in ordinary builds; a test build needs the explicit `--dart-define=PAIRZEE_NATIVE_CALL_UI=true` flag **and** a test API with the linked #21 backend patch. Old clients and chat/game push still use the existing notification path. Android 24/25 use the previous call notification in this version.

The Android side checks the account and pair for each Firebase data event, caps the ring lifetime, remembers recently canceled IDs, and ignores stale or mismatched actions. Answer and Decline hand off to the signed-in app and the server checks the exact ringing call ID before accepting or rejecting. The private lock-screen view closes on the same call ID's cancel or expiry without showing chats or user info. A cancel push can be lost, so OS notification timeout and the local lock-screen deadline remain necessary.

Confirm with two test phones, after a real FCM-enabled QA build on an isolated backend:
- App swiped away and screen locked or unlocked; both audio and video.
- Ringtone in Sound, vibration in Vibrate, and no forced override of Silent/DND. Confirm the ring behavior for the full ringing period; Android owns heads-up expansion and lock-screen permissions.
- Answer, Decline, caller hangs up before and after alert, natural expiry, rapid redial; stale controls never answer a newer call.
- Deny full-screen or notification permission; check the expected OS fallback.
- Old beta.4 alert and chat/game notification flows still work. Actual sound, vibration, terminated app FCM arrival and live WebRTC remain unverified until this check.

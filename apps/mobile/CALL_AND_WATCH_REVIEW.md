# Calls and Watch Together

- Call signaling is buffered until the native peer connection has its local
  tracks, then applied in order. Android prepares ICE and local capture in
  parallel, starts video at smaller capture dimensions, and attempts one
  bounded ICE restart after a drop. None of these changes guarantee device
  media latency.
- Watch uses YouTube's official embedded player, a shared server timestamp, and
  acknowledged commands. Owners can disable embedding; a WebView may also
  need a user gesture before it plays. Those cases are surfaced in the screen.
- Both features require the standalone Node API (the entrypoint that runs
  Socket.IO). Deploy the matching API before distributing a new APK. Pair Space
  session state is held in that realtime process; do not assume two separate
  instances share it. The call ICE route only offers relay candidates when
  `TURN_URLS` and `TURN_SECRET` are correctly configured on the API.

## Validation

From the repository root, after installing dependencies:

```sh
node --import tsx --test apps/api/test/*.test.ts
npm run typecheck -w @f2s/api
npm run build -w @f2s/api
cd apps/mobile
flutter pub get
PAIRZEE_CALL_SCREENSHOTS=/tmp/pairzee-call-watch flutter test
```

The Socket.IO tests exercise signaling and shared playback commands, not the
actual media. Widget screenshots use fictional data. The Watch screenshot uses
a labeled placeholder because the Flutter test engine does not play Android
WebView video.

Before an Android release, use two signed-in test accounts on two phones:

1. On Wi-Fi, place a voice call and accept it. Check two-way audio, mute, speaker,
   hangup and redial. Repeat for video, including camera flip and preview.
2. Repeat with one device on cellular. Check the real connection setup time,
   audio/video delay and whether the selected candidate is direct or TURN relay.
   Check one network switch, declining a call, and a push-open for a background
   callee. Do not copy TURN credentials, SDP or real call content into a report.
3. In Watch Together, paste an embeddable YouTube link. Load, pause, seek and
   resume from both phones. Check resync after foregrounding the app and that
   videos whose owners disable embedding show an actionable error.

4. Start playing the same clip on both phones. On phone A, switch from Watch
   to Profile, then Find Pair, then back to Pair Space. Confirm the dock stays
   visible, the same video keeps advancing on both phones, and returning does
   not restart it. Repeat with phone B navigating. Pause and seek from each
   phone while the other is viewing a different tab; confirm both controls and
   timestamps match. Verify behavior on a compact phone too.
5. Hide the dock on one phone or cover it with the full-screen call UI. Only
   that phone should pause playback; the other should continue. Return to
   Watch and check it follows the current shared position. Repeat by opening
   home/Recents to ensure there is no background YouTube audio.

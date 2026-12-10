# Pairzee / Roseglass
One visual language for the original Android app. Keep the Pairzee identity, the current account, pair, and feature set. No backend, route, deep link or permission contract changes. The public download is not a staging surface.

## Foundations
Light: rose-paper backdrop, near-white readable glass, deep plum ink; the existing navbar's baby-pink/lilac gradient remains the only primary-action gradient. Dark: near-black plum, violet-tinted sheets, rose/lilac highlights. Green, amber and red are reserved for meaning, not decoration. Use visible input outlines, 48dp interactive targets, clear pressed/focus/selected states, and contrast checked over actual composites. Type hierarchy: headline / supporting sentence / label; avoid multiple headings competing above the first action.
Use one soft rim and one shadow on primary glass surfaces; flat or solid fills for text, settings rows, boards and dense message lists. No live fullscreen blur or backdrop ticker. Densely interactive surfaces, like Drag to move, Canvas and Video, must stay lightweight.
Motion: 80ms press response, 240ms navigation pill travel, 250ms content entrance and no hidden interactivity while it settles. An entrance moves only a few pixels. No generic full-screen sweep on await. Reduced Motion removes decorative motion without taking away feedback. Audio/call rings and the LIVE notch communicate real state, not ornamental activity.

## Screen/state checklist
- Bootstrap: retain stable wordmark and a quiet loader, no minimum splash delay. Recovery and security failures remain readable with one path forward, no animation that keeps signed-out content around.
- Navigation: aligned logo, 48dp theme/alerts/avatar targets, capped notification badge, three equal destinations and one travelling active pill. Preserve account menu and unread signals. Existing media/call hosts must stay mounted across dark/light changes. Respect system insets and large fonts.
- Entry: Google/email and optional invite shortcuts with a clear hierarchy. Auth input keyboard, valid/incomplete code, resend cooldown, wrong or expired code, and session interruption. Onboarding profile, fields, media permission, completion and error states.
- Find Pair: filter selection, candidate details and CTA order, request inbox, offline/loading/retry/empty, safety actions and no-match cases.
- Pair Space: first paired/unpaired, reconnect, header and live mood, invites, access to chat/audio/video, exact tab state; private LIVE signals and partner idle. No reintroduction of Hangout.
- Chat: readable bubble in both themes, sender/receiver separation, quoted replies, typing, reactions, timestamp/Sent/Seen, attachments and voice recording/send/retry; keyboard must not cover controls.
- Watch, Draw, Browser: Watch URL and empty plus active playback/docked mode and reconnect; Draw controls distinct from board, preserve gestures and quiet restore; browser room access/status and safe exit if present.
- Games: hub, invitations, waiting, board after every move, readable score below each of nine games, winner/draw, rematch and Resume Chess. Preserve legality/turn state and game interactions.
- Calls: incoming, outgoing, active audio and video, reconnect, mute, swap, mini-player and PiP. Preserve tap-to-toggle controls, Safe Area and Answer/Decline, foreground service and theme change continuity. Native permissions and notification appearance remain system-owned.
- Notifications: unread/empty, grouping, options, error/retry and request deep links; retain single launch behavior. Profile: own picture, mood, editing, option menus, confirmations and failures. Admin: clear headings and readable metrics; no access changes.
- System/dynamic surfaces: shared menus, bottom sheets, dialogs, snackbars, inputs, disabled and working states; do not skin Android permission, file or account pickers.

## Evidence gates
Inspect rendered Dart screenshots, not mocks: light/dark and small phone/light/dark with large type; include loading, empty, error and realistic populated states. Cover actual route interactions including all nine boards, keyboard, theme switch, main navigation and reduced motion. Run Dart analyzer, full widget suite, Android build, and profile on hardware before declaring performance or calls verified. Signed private preview is not permission to replace the public APK. Real paired phones remain necessary for Google/account-code delivery, camera/mic/PiP, actual YouTube, Android closed-app pushes and handoff.

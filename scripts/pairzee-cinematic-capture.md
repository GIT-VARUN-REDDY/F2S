# Pairzee cinematic capture inventory

Run `bash scripts/pairzee-cinematic-capture.sh /tmp/Pairzee-captures` after
Flutter package resolution, with `PAIRZEE_SCREENSHOT_FONT_DIR` pointing at the
Flutter engine `material_fonts` cache. CI uploads PNGs, per-group test logs,
and the actual generated inventory, including partial output on failures.

- **390dp app shell:** startup, Google/email entry, onboarding, locked PairSpace,
  Discover and filters, Profile and Settings, paired Games/Draw/Watch shell,
  unread and mood states; both light and dark.
- **PairSpace journey:** paired home/arcade, drawing surface, actual chat
  sheet and keyboard-state layout; both themes at a compact test viewport.
- **Watch:** entry, shared fixture, ready/paused widget states; both themes.
- **System:** notifications, permission education, ring, active call with
  synthetic renderers, minimized call and moderator screens; both themes.
- **Games:** all eight actual Flutter game boards with fixture server states
  and Chess hints; both themes.
- **Appearance:** actual Profile → Settings → Theme templates route and the
  light/dark live preview for Sea Glass.

Synthetic accounts/data/renderers only. The suite does not capture real
authentication/provider UI, Android Settings/installer, a real keyboard,
camera/telephony, or streaming and embedded YouTube pixels. This is not
handset, live-backend or video-playback certification.

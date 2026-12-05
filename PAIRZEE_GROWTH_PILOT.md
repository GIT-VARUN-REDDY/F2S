# Pairzee: Same Brain pilot

This pilot tests whether the app gives two people something worth coming back for.
It is independent of the closed-app push release gate. The feature stays off in
production until a coordinated pilot is authorized. No new scheduled or progress
push notifications, public feed, paid ads, or permanent streak pressure.

## User flow

1. In Find Pair, generate a private one-time invite and share it via the Android
   share sheet. The recipient can open the Android download page in their
   browser, copy the short code, and enter it in the app after installing.
   A code does not give access to a profile or a previous answer. The inviter
   must explicitly accept the request within the app.
2. Pair Space shows one daily two-choice challenge. Each person answers as
   themselves and predicts their partner's answer. Both answers are revealed
   only after both submit. Someone can miss a day without losing progress.
3. If a hosted matching window has been configured, Find Pair shows the actual
   upcoming window in local time. Known-person invites and ordinary Find Pair
   remain available independently.

## Before opening the pilot

- Keep `GROWTH_PILOT_ENABLED` unset or `false` on the production API until
  launch approval. Enable it only on the pilot target first. To show a scheduled
  window, set both `GROWTH_MATCHING_STARTS_AT` and
  `GROWTH_MATCHING_ENDS_AT` as ordered ISO timestamps with offsets. Omit both
  to hide the window. Challenges change at midnight Asia/Kolkata.
- Before opening it to real users, confirm that the privacy notice explains the
  new challenge answer and pilot milestone retention, separately from chat.
- Deploy the API, Android test build, and Android-only invite page to compatible
  test targets. Set the invite page's APK target to the compatible signed build
  before handing anyone the link. The current public beta.3 cannot redeem these
  codes. Check security and release flags before sending invites.
- Use fictional accounts for smoke testing. Walk through the invite in a clean
  browser, verify code copy on Android, redeem after onboarding, accept from
  Requests, submit on both devices at different times, and check the reveal,
  repeated-submit behavior, a third account, and the next date boundary.
- Verify the feature-disabled path still lets existing Android versions work.
- Confirm any scheduled matching window and only then configure it. Start with
  a small opted-in group, e.g. 30 pairs observed for two weeks; do not contact
  or automatically enroll anyone from the production database.
- Do not promote stable before actual closed-app chat and game-invite delivery
  is verified on Android. Keep any new challenge alerts off separately.

## Read the pilot

- **Invite conversion:** accepted pairs / generated invites. Look separately at
  redeemed codes versus accepted requests to locate the drop-off.
- **Activation:** newly activated pilot pairs with both first answers complete
  within 24 hours of pairing / newly activated eligible pilot pairs.
- **Day 7 pair return:** eligible cohort pairs in which both members perform a
  qualifying challenge action on day 7 / eligible pairs old enough to observe.
  Report numerator and denominator for the invite-originated cohort; avoid
  claiming significance on this pilot.
- Do not count notifications or app opens as meaningful participation. Keep
  metrics aggregated and avoid logging invite codes, answer text, or personal
  profile data. If invite conversion fails, improve installation and onboarding;
  if activated pairs do not return, change the challenge before adding more.

Authorized admin accounts can read the aggregate 30-day report from
`GET /api/growth/metrics`. Day 7 is the 24-hour period beginning seven days
after pairing, not a calendar-day count. The report does not contain answers,
invite codes, or profile data. Challenge records expire after eight days and
are removed on unpair. Invite and milestone records expire after 31 days; an
invite itself expires after 24 hours and can only be redeemed once.

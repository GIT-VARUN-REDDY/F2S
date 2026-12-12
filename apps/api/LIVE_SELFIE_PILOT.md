# Discover live-selfie pilot

Off by default. Finish device and privacy review before publishing the feature or changing production flags.
The existing clear-face rule is independent. This patch changes Discover visibility only:
no new verification requirement is applied to existing chats, pair membership, games, or calls.

- Run `node apps/api/fetch-live-selfie-models.mjs` in the deployment artifact build if using
  the pilot. Both binaries must pass SHA-256 verification. The 1:1 SFace model is Apache 2.0
  and Anti-Spoof-MN3 uses the MIT-licensed RGB classifier. The service decodes and compares
  images in its own CPU process; only the existing versioned main profile photo is delivered
  by its existing host. The live capture is not exposed to the host or sent to a biometric API.
- Keep `DISCOVER_SELFIE_ENFORCED=false`, set a comma-separated
  `DISCOVER_SELFIE_PILOT_ACCOUNTS` of explicitly consenting fixture account IDs, and set
  `DISCOVER_SELFIE_ENABLED=true` only on the intended test deployment. Don't use people's
  existing profile photos for QA without their approval. A disabled flag is instant rollback
  after redeploy, with no data migration required.
- Raw captures, their temporary comparison vectors, and numeric confidence scores are not
  stored, logged, placed in public media, or sent in responses. The app attempts to delete the
  private camera temporary JPEGs on every exit path after capture. The server holds one bounded
  challenge for two minutes; it consumes it once, checks that the committed first JPEG hasn't
  changed, and atomically verifies the same main-photo asset. The signed normal profile upload
  cannot overwrite an approved asset. Switching to another photo discards the match status.
- Label the check as main-photo verification, not identity, age, or ownership verification.
  A turn challenge and an RGB classifier are not protection against all replay, camera injection,
  or generated media. The thresholds here are pilot-only. Never advertise strong spoof resistance.
- Before broad rollout, measure acceptance for genuine consenting users under common lighting,
  orientations and phones, and rejection for different people, printed photos and screen replay.
  Verify permissions, clear failure/retry, retention/error logs, and existing Pair Space
  continuity. Measure cold/warm runtime and memory on the target host; calibrate independently.
  Offer human review or another path before blocking discovery for unresolved mismatches.
  Publish a biometric capture and deletion notice before enabling for actual users.
- Old apps cannot start the selfie flow. Keep enforcement off until an unchanged-package,
  production-signed APK is available and verified from the official website, the device/abuse
  gates above succeed, and there is an upgrade grace period.

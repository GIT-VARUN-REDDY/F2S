# Android profile-photo gate rollout

Off by default (`PROFILE_FACE_GATE_ENABLED=false`). Do not enable before a
repair-capable Android build is publicly downloadable and tested with an
existing account and a new account. Verify actual Cloudinary upload and JPEG
delivery on an account you control. Monitor clean-photo false rejects, detector
availability, and memory on the Render service. If the checked profile cannot
be saved, turn the flag off and restart the API; no database backfill is needed.
The new feature does not modify existing pairs or unrelated records.

For the current authenticated account, sign-in, profile responses and
`GET /api/auth/me` report `profilePhotoRequired`. Check it when the app
opens and resumes. Do not infer account identity from a pass.
Profile upload continues through `POST /api/uploads/sign` with
`{"kind":"profile"}`. For an onboarded user,
`PATCH /api/profile/main-photo` with `{"publicId":"…"}` checks the uploaded
photo and returns `{user}`. A full six-photo gallery replaces its old main
photo only and preserves all five secondary photos. New onboarding through
`PUT /api/profile` checks its first photo. A checked photo remains checked
when reordered; using a different unchecked main photo requires a new check.

While enabled, an unchecked account cannot open Find Pair, use Pair Space
chat/calls/worker routes, register a realtime connection or make new pairs.
It is excluded from Find Pair, daily picks, rewind and incoming/outgoing
pending pair lists visible to others. Pending pair requests and active pairs
are preserved and can reappear after repair. Native call rings cannot be
delivered to an unchecked recipient. Authentication, upload, safety, settings,
unpair, and account deletion remain possible. No email is sent for this rule.

- `403 PROFILE_PHOTO_REQUIRED`: refresh `/auth/me`, show the repair screen.
- `400 PROFILE_PHOTO_NO_CLEAR_FACE`: ask for a bright, clear photo of one face.
- `503 PROFILE_PHOTO_CHECK_UNAVAILABLE`: recoverable; keep the uploaded asset
  available to retry. Do not mark a failed infrastructure check as a bad photo.

Only an owner-scoped, versioned and signed Cloudinary JPEG is read and checked by
the API. Use Cloudinary's default EXIF orientation normalization rather than
forcing `a_auto`; the latter rotated the untagged test portrait on the hosted
path. If pixels still arrive sideways, the same detector, size cutoffs and
confidence run on bounded 90-degree in-memory rotations as a fallback. No
derived rotation is uploaded, stored or shown to another user. No additional
service, liveness test, face identity template, or model network download is
involved. The single-face model can make mistakes and can
pass photos of other people or realistic synthetic photos; the account holder
must follow the original-photo instruction. This is separate from the optional
moderator-reviewed selfie badge.

## Optional deployment preflight

Temporarily set `PROFILE_FACE_PREFLIGHT=true` with
`PROFILE_FACE_GATE_ENABLED=false` on the persistent API service, redeploy,
and wait until that deployment logs `Profile photo preflight` with
`status: passed` and `cleanup: ok`. This is required before any global gate
activation, in addition to the two real-app account tests above. This check
starts at most once per process after listen, does not block health checks,
and is skipped entirely if the gate is on. Do not leave preflight on across
routine restarts. After confirming the expected release, turn it off before
enabling the gate; no automatic change to the gate is made on either result.

The check accepts the checked-in public-domain NASA portrait and rejects a
generated blank image locally, then requires the same results through the
exact production signed JPEG/Cloudinary metadata/inference pipeline. Each
control has its own isolated, randomly named asset in `f2s/diagnostics`;
both exact assets are removed in a final cleanup step. It performs no
database writes and never accesses customer photos. Logs contain
status, fixed stage labels and, for failed delivery HTTP responses, the
numeric HTTP status only. They never contain URLs, cloud keys, raw photos,
or SDK errors. `delivery-*` identifies the signed JPEG fetch (not the
upload); `jpeg-decode` or `jpeg-dimensions` identifies the delivered image;
`model-load` and `model-inference` identify local detector infrastructure;
`face-criteria` means inference ran and returned a verdict. If only the
positive delivery fails face criteria, logs compare source and delivered
control dimensions, candidate counts and best qualifying score/size; no
coordinates, face data or raw image are logged. A local-positive failure is
a packaged model/runtime/fixture problem, not a Cloudinary diagnosis.
If a network timeout or service termination leaves cleanup unconfirmed,
inspect only the `f2s/diagnostics/profile-face-preflight-*` diagnostic
assets in Cloudinary, then rerun preflight; do not enable the gate on a
failed, missing, or stale result. This does not prove profile upload
permissions, identity, or handset behavior.

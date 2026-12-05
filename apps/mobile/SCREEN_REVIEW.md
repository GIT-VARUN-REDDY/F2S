# Pairzee Android screen review

The visual review test renders the app's Flutter widgets at a 390 × 844 logical phone viewport (plus a 320 × 700 dark-mode sign-in) with fictional account data. It does not sign in to a production account. Screenshots are written only when the output directory is set.

```sh
cd apps/mobile
flutter pub get
PAIRZEE_SCREENSHOT_DIR=/tmp/pairzee-screens flutter test test/screen_review_test.dart
flutter test
```

The review covers the startup shell, sign-in/sign-up, password recovery, all four onboarding steps, locked Pair Space, profile and settings, discovery and its filters, paired Games/Draw/Watch layouts, and the session retry screen. The fixtures do not establish that the real backend or Android plugins work on those screens.

The API's local HTTP test starts the actual Express app with test configuration. It checks the Android client header, Google configuration response, signed-out session and discovery responses, and the unavailable-database readiness status. It does not access production data.

Before distributing a signed APK:

- Install over the previous public APK and also try a fresh install. Check cold start, back navigation, the keyboard, and large text on a physical Android phone.
- Complete Google and email auth, onboarding and recovery using test accounts with the intended API. Check an offline startup and recovery without clearing a valid session.
- Use two test accounts for Find Pair filters, pairing, chat, any advertised shared activity, reconnect, calls and a background push. Verify that a real move or message arrives on both devices.
- Check download and updater behavior against the intended signed release. A green web build is not Android release verification.

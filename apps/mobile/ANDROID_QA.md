# Pairzee Android combined QA

This build combines the Android stability, nine-game, calling, and Watch Together patches. Its debug APK defaults to a matching local backend, not the public service. It has the same application ID as the live app but a test signing key. Use phones without a production install; do not uninstall a live copy to run this test.

## Start the matching backend

1. Check out `dot/pairzee-android-combined` on the test computer. Install Node 22 and Android platform tools (`adb`) and make sure Docker is running.
2. Run `docker run --rm --name pairzee-qa-mongo -p 127.0.0.1:27017:27017 mongo:7` in another terminal. This creates a disposable database; do not use the live database.
3. From the repo root, run `npm ci`, copy `.env.example` to `.env`, and run `node scripts/gen-secrets.mjs`. Put generated values in `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET`, and `WORKER_SHARED_SECRET`. Use `MONGODB_URI=mongodb://127.0.0.1:27017/pairzee_qa` and set `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY`, and `CLOUDINARY_API_SECRET` to `test` unless testing photo uploads with a separate test Cloudinary account. Leave email, Redis, Google, and push credentials unset for the basic test.
4. Run `npm run build -w @f2s/api` followed by `npm run start -w @f2s/api`. Confirm `http://127.0.0.1:4000/api/health` returns successfully. Use a trusted test computer and network; do not forward this port publicly.
5. Download and unzip the **Pairzee-Android-QA** artifact from the review branch's GitHub Actions run. Connect both Android phones with USB debugging. Use `adb devices`, then run `adb -s SERIAL reverse tcp:4000 tcp:4000` and `adb -s SERIAL install Pairzee-Android-QA.apk` for each serial. Pair the two phones on the same Wi-Fi for the initial media test.

## Check on both phones

- Register `pairzee-qa-a@example.test` and `pairzee-qa-b@example.test` with different test passwords. For full onboarding including photo upload, use a separate test Cloudinary account and fictional profile photos. For Pair Space-only testing without Cloudinary, register both accounts normally, and then run the commands below **only** in the disposable test database while still in onboarding:

  ```javascript
  // Open with: docker exec -it pairzee-qa-mongo mongosh pairzee_qa
  db.users.updateOne({email: "pairzee-qa-a@example.test"}, {$set: {
    onboarded: true, discoverable: true, gender: "man", lookingFor: ["woman"],
    dob: ISODate("1995-01-01"), city: "QA City",
    location: {type: "Point", coordinates: [77.60, 12.97]}
  }})
  db.users.updateOne({email: "pairzee-qa-b@example.test"}, {$set: {
    onboarded: true, discoverable: true, gender: "woman", lookingFor: ["man"],
    dob: ISODate("1995-01-01"), city: "QA City",
    location: {type: "Point", coordinates: [77.60, 12.97]}
  }})
  ```

  Force-close and reopen the app on both phones to fetch the new profiles. From Discover, pair the two accounts and confirm the request, acceptance, and Pair Space on both phones.
- Open every game. Alternate at least one valid move from each side. Confirm the other phone displays the same board, turn, result and rematch. Try one invalid/out-of-turn move and reconnect after moving.
- Check the panel below every board: **You** stays on the left; the displayed colour, symbol or side should match the board. Pong shows points, Reversi discs, Checkers remaining pieces, Dots & Boxes claimed boxes, Mancala stored stones, and Battleship enemy ships sunk. Tic-Tac-Toe, Connect 4 and Chess show round wins and draws. Use this revision of the backend for rematch totals; the totals are for the current session, not an all-time leaderboard. After a win or draw, tap Rematch and confirm each player's tally follows them when sides swap. A new invitation resets the tally.
- Make voice and video calls in both directions. Verify outgoing, incoming, accepted, permission, reconnect, and hangup screens. Record tap-to-first audio/video times in three runs. Check mic, camera, rotate, and speaker controls; try another network with a test TURN relay before assessing production.
- Try a public, embeddable YouTube video on both phones. Confirm actual picture and sound, shared play/pause/seek, and resync after backgrounding or reconnecting. Check that a nonembeddable video reports a useful error. These checks require real devices and are not covered by the visual fixture.

## Verify real Android push

The GitHub QA artifact does not include Firebase app configuration and cannot
receive remote push. Local alerts while the app is open do not count as a push
test. For a real isolated test:

1. In a separate Firebase test project, register the Android app using the
   application ID in `android/app/build.gradle.kts`. Put its downloaded
   `google-services.json` in `apps/mobile/android/app/` locally. Set
   `FIREBASE_SERVICE_ACCOUNT_JSON` privately on the matching test API using
   that project's messaging-enabled service account. Do not commit credentials.
2. Build the debug APK locally with `flutter build apk --debug --dart-define=API_URL=http://127.0.0.1:4000`.
   Use the USB and disposable-backend setup above. Open the app on both phones,
   sign in with paired test accounts, and grant Android notification permission.
3. From one phone, send a chat message, game invite and incoming call. Check
   the recipient in the foreground, on the lock screen, and after swiping the
   app out of Recents. Record delivery and tap behavior separately. Do not use
   Android Force stop for the normal closed-app test; reopen the app if it was
   force-stopped. For the offline baseline, close the recipient's other browser
   and app sessions. Then deliberately leave a browser tab open and retest to
   detect socket-suppressed pushes.
4. Sign in again after closing the app and confirm registration still works.
   Reject notification permission and test Pairzee Do Not Disturb separately.
   Confirm calls arriving after the ring window do not show as fresh calls.

### Build Firebase QA through GitHub Actions (no USB or signing key)

1. Create a separate Firebase test project and register Android package
   `app.pairzee.pairzee.pushqa`. Use a separate HTTPS staging API and disposable
   MongoDB containing only test accounts. On staging only, configure its Firebase
   sender with the service account from the same QA project.
2. In GitHub, create the Actions environment `pairzee-push-qa` restricted to the
   review branch. Set repository Actions variables `PAIRZEE_PUSH_QA_API_URL` (HTTPS
   origin, no path) and `PAIRZEE_PUSH_QA_FIREBASE_PROJECT` (the exact project ID).
   Save the Android `google-services.json` contents as the environment secret
   `PAIRZEE_PUSH_QA_GOOGLE_SERVICES_JSON`. **This is the Android app config, not
   the private service account JSON**, which stays on the staging server.
3. Set the repository Actions variable `PAIRZEE_PUSH_QA_ENABLED` to `true`.
   Push a new commit to the review branch to trigger the QA job after these are
   ready. Do not copy config or server credentials into Git or chat.
4. Download the **Pairzee-Push-QA** artifact only after the job verifies the QA
   package and Firebase resources. It installs alongside the public app as
   **Pairzee Push QA**. No release signing key or device USB access is required.
   Install on two phones, pair two test accounts, then run the closed-app checks
   above. A passing build alone does not certify FCM delivery.

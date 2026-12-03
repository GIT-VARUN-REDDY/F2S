# Pair Space game checks

The game board tests render the same `PairzeeGameBoard` used by the app. Each
fixture includes an opening position and the server's post-input snapshot from
a two-account run. The tests tap the real board, assert the emitted move, render
the resulting board, and check that another move is blocked when it is the
partner's turn. Pong uses a press and a release, not a turn-based move.

To regenerate the fixtures, start a disposable MongoDB on localhost and run
from the repository root:

```sh
PAIRZEE_TEST_MONGO=mongodb://127.0.0.1:27189 \
PAIRZEE_GAME_FIXTURES=apps/mobile/test/fixtures \
node --import tsx --test apps/api/test/pair-space-live.test.ts
```

The test creates and removes its own uniquely named database. Requires two
local test Socket.IO clients; it does not touch production accounts. It covers
accepting a pair, live chat, two moves in every turn-based game, a Pong input,
and restoring a Tic-Tac-Toe board after reconnecting.

```sh
cd apps/mobile
flutter pub get
PAIRZEE_GAME_SCREENSHOTS=/tmp/pairzee-game-screens flutter test
```

The screenshots are Flutter test renders at 390 × 844 logical pixels. This does
not verify the deployed API, Android installation, game invitations via push,
or live performance on two physical phones. The current backend chat history
endpoint does not persist chat; the live-text check is not an offline-delivery
or message-history test.

# Pairzee Our World: first release

The first release adds two things to the **Games** landing area of a paired
member's Pair Space. It doesn't change Draw or Watch when those tabs are open.

- **Your Turn:** a shared drawing prompt for the current server day (UTC).
  Each person draws their own half separately. They can submit at different
  times, and the other drawing is returned only when both have submitted.
  An unfinished day does not carry a penalty or break a streak.
- **Vibe Together:** suggests a real Pairzee activity from both members'
  available moods. A temporary choice in the sheet doesn't replace the saved
  mood. Users can ask for another suggestion; opening a suggestion doesn't
  send a message or auto-dial.

## Isolated preview

Use a disposable/staging API and database, never real production accounts for
QA. Set `PAIRZEE_OUR_WORLD_PREVIEW=true` in that API environment. Run the Flutter
app pointing to the staging API with both of these switches:

```sh
flutter run --dart-define=PAIRZEE_OUR_WORLD_PREVIEW=true \
  --dart-define=API_URL=https://your-staging-api.example
```

The 1.0.20 Android release builds with Our World enabled. Keep the same Dart
define in subsequent Android release builds. The production API release enables
Your Turn by default and accepts an explicit false flag for rollback. Evolving rooms, pets, the shared feed, weekly recaps, and shared
goals are intentionally out of scope for this first slice.

## Acceptance flow

1. Start with a matched pair of two QA users in a disposable database. Both
   should get the same prompt and server day.
2. As the first user, submit a half and check again. Their own half remains
   visible; the other user's drawing isn't sent or shown.
3. As the second user, submit a different half. Both halves appear now. Reopen
   or check again as the first user to see their reveal too.
4. An old pair ID or old day cannot submit into the current pair or round.
   Repeated sends cannot replace the first drawing.
5. With calm moods set, Vibe Together can open Watch. Trying a different
   activity or dismissing it does not trigger a call, send a chat, or write a
   mood. A call suggestion opens a separate explicit choice.

For a later beta, measure pairs where both contribute in week one and come back
for another shared activity in week two. This preview doesn't add new analytics.

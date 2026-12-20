#!/usr/bin/env bash
# Run from any working directory with Flutter packages already installed.
set -euo pipefail
cd "$(dirname "$0")/../apps/mobile"
output="$(realpath -m "${1:?Specify an output directory}")"
mkdir -p "$output"
fonts="${PAIRZEE_SCREENSHOT_FONT_DIR:?Set PAIRZEE_SCREENSHOT_FONT_DIR to Flutter material_fonts}"
test -s "$fonts/Roboto-Regular.ttf"
test -s "$fonts/MaterialIcons-Regular.otf"
export PAIRZEE_SCREENSHOT_FONT_DIR="$fonts"
export PAIRZEE_THEME_FONT="$fonts/Roboto-Regular.ttf"
export PAIRZEE_CINEMATIC_CAPTURE=1
status=0
run() {
  local label="$1"; shift
  "$@" >"$output/$label.log" 2>&1 || { tail -80 "$output/$label.log"; status=1; }
}
for mode in light dark; do
  dark=0; [[ "$mode" != dark ]] || dark=1
  run "shell-$mode" env PAIRZEE_CAPTURE_DARK="$dark" PAIRZEE_SCREENSHOT_DIR="$output/$mode/shell" \
    flutter test --no-pub --reporter expanded test/screen_review_test.dart
  run "watch-$mode" env PAIRZEE_WATCH_DARK="$dark" PAIRZEE_CALL_SCREENSHOTS="$output/$mode/watch" \
    flutter test --no-pub --reporter expanded test/watch_screen_review_test.dart
  run "games-$mode" env PAIRZEE_GAME_DARK="$dark" PAIRZEE_GAME_SCREENSHOTS="$output/$mode/game-boards" \
    flutter test --no-pub --reporter expanded test/game_board_screens_test.dart
done
run mini env PAIRZEE_WATCH_MINI_SCREENSHOTS="$output/both/watch-mini" \
  flutter test --no-pub --reporter expanded test/watch_navigation_host_test.dart
run pair env PAIRZEE_ROSEGLASS_PAIR_SHOTS="$output/both/pair-space" \
  flutter test --no-pub --reporter expanded test/roseglass_pair_flow_test.dart
run system env PAIRZEE_SYSTEM_SCREENSHOTS="$output/both/system" \
  flutter test --no-pub --reporter expanded test/roseglass_system_screens_test.dart
run cinema env PAIRZEE_WATCH_SCREENSHOTS="$output/both/watch" \
  flutter test --no-pub --reporter expanded test/watch_cinema_visual_test.dart
run theme env PAIRZEE_THEME_SCREENSHOTS="$output/both/themes" \
  flutter test --no-pub --reporter expanded test/appearance_studio_test.dart
find "$output" -type f -name '*.png' -printf '%P\n' | sort > "$output/inventory.txt"
cat "$output/inventory.txt"
test -s "$output/inventory.txt"
exit "$status"

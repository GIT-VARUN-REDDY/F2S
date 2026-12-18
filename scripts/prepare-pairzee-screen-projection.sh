#!/usr/bin/env bash
# Isolated prototype only. Does not modify the pinned production dependency.
set -euo pipefail
cd "$(dirname "$0")/../apps/mobile"
test ! -e pubspec_overrides.yaml || { echo 'Existing pubspec_overrides.yaml; use a fresh checkout'; exit 1; }
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
curl -fsSL --retry 2 'https://pub.dev/api/archives/flutter_webrtc-0.12.12%2Bhotfix.1.tar.gz' -o "$d/upstream.tgz"
echo "b832dc76c0d1577f14aaf35e9c38d4ed7667cbc89c492b7bf4505d8d5f62e08b  $d/upstream.tgz" | sha256sum -c
test ! -e .dart_tool/pairzee_native_projection
mkdir -p .dart_tool/pairzee_native_projection
tar -xzf "$d/upstream.tgz" -C .dart_tool/pairzee_native_projection
patch --batch --forward -d .dart_tool/pairzee_native_projection/android -p1 < ../../scripts/pairzee-webrtc-screen-projection.patch
printf 'dependency_overrides:\n  flutter_webrtc:\n    path: .dart_tool/pairzee_native_projection\n' > pubspec_overrides.yaml

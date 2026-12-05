#!/usr/bin/env bash
# Releases Accounts Note from this machine with Fastlane. Secrets stay local
# (android/key.properties, android/fastlane/.env, ios/fastlane/.env).
#
#   ./release.sh <internal|beta|release> [android|ios|all] [option:value ...]
#
#   ./release.sh internal                  # Android → internal testing
#   ./release.sh beta android build:6      # Android → closed testing, build 6
#   ./release.sh release all version:1.1.0 # Android production + App Store
#
# iOS needs a Mac with Xcode. See README "Releasing with Fastlane".
set -euo pipefail

channel="${1:-}"
platform="${2:-android}"
case "$channel" in
  internal | beta | release) ;;
  *)
    echo "Usage: $0 <internal|beta|release> [android|ios|all] [option:value ...]" >&2
    exit 64
    ;;
esac
shift # the channel
case "$platform" in
  android | ios | all) [[ $# -gt 0 ]] && shift ;; # the platform, if given
  *:*) platform=android ;; # An option given without a platform.
  *)
    echo "Platform must be android, ios or all, not '$platform'." >&2
    exit 64
    ;;
esac

root="$(cd "$(dirname "$0")" && pwd)"

# Ruby, Bundler and Fastlane come from the one-time setup.
if ! command -v bundle >/dev/null 2>&1 ||
   ! (cd "$root/android" && bundle exec fastlane --version >/dev/null 2>&1); then
  echo "Fastlane is not set up on this machine yet. Run this once first:" >&2
  echo "  ./scripts/setup-release.sh" >&2
  exit 1
fi

run() {
  local dir="$1"
  shift
  (cd "$root/$dir" && bundle exec fastlane "$channel" "$@")
}

if [[ "$platform" == android || "$platform" == all ]]; then
  run android "$@"
fi
if [[ "$platform" == ios || "$platform" == all ]]; then
  if [[ "$(uname)" != Darwin ]]; then
    echo "iOS releases need a Mac with Xcode; skipping iOS." >&2
    if [[ "$platform" == ios ]]; then exit 1; fi
  else
    run ios "$@"
  fi
fi

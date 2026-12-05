#!/usr/bin/env bash
# The release pipeline, run from this machine. Secrets stay local
# (android/key.properties, android/fastlane/.env, ios/fastlane/.env).
#
#   ./release.sh <internal|beta|release> [android|ios|all] [option:value ...]
#
#   ./release.sh internal                  # Android → internal testing
#   ./release.sh beta android build:6      # Android → closed testing, build 6
#   ./release.sh release all version:1.1.0 # Android production + App Store
#
# Stages, each stopping the release if it fails:
#   1. preflight  committed work only; a production release also has to be
#                 on master and pushed, so what ships is what is on GitHub
#   2. checks     scripts/ci.sh: analysis, tests, backend and rules tests,
#                 the same checks GitHub runs on every push
#   3. build      signed with the upload key, which is then verified
#   4. upload     Google Play (and App Store Connect)
#   5. tag        the released commit, e.g. android-v1.0.0+6-internal
#
# ALLOW_DIRTY=1 skips the committed-work check for a quick internal build.
# iOS needs a Mac with Xcode. See README "Tests on GitHub, releases with Fastlane".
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
cd "$root"

stage() { printf '\n\033[1;36m▶ %s\033[0m\n' "$*"; }
fail() {
  printf '\n\033[1;31m✗ %s\033[0m\n' "$*" >&2
  exit 1
}

# Ruby, Bundler and Fastlane come from the one-time setup.
if ! command -v bundle >/dev/null 2>&1 ||
   ! (cd "$root/android" && bundle exec fastlane --version >/dev/null 2>&1); then
  fail "Fastlane is not set up on this machine yet. Run once: ./scripts/setup-release.sh"
fi

stage "1/5 Preflight"
if ! git diff --quiet || ! git diff --cached --quiet; then
  if [[ "${ALLOW_DIRTY:-}" == 1 ]]; then
    echo "  ! Uncommitted changes are included (ALLOW_DIRTY=1)."
  else
    git status --short
    fail "Commit your changes first, so the release is a known commit (or ALLOW_DIRTY=1 for an internal test build)."
  fi
fi
branch="$(git rev-parse --abbrev-ref HEAD)"
if [[ "$channel" == release ]]; then
  [[ "${ALLOW_DIRTY:-}" == 1 ]] && fail "A production release cannot include uncommitted changes."
  [[ "$branch" == master ]] || fail "Production releases are made from master (you are on $branch)."
  git fetch --quiet origin master || fail "Could not reach GitHub to compare with origin/master."
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/master)" ]] ||
    fail "master is not the same as GitHub's. Pull or push first, so what ships is what is on GitHub."
fi
sha="$(git rev-parse --short HEAD)"
echo "  ✓ $channel release of $sha on $branch"

stage "2/5 Checks (scripts/ci.sh: the same as GitHub's Tests workflow)"
scripts/ci.sh all || fail "Checks failed; nothing was built or uploaded."
# The lanes skip their own run of the checks for this exact commit.
export ACCOUNTS_NOTE_CHECKED_SHA="$(git rev-parse HEAD)"

run_lane() {
  local dir="$1"
  shift
  stage "3–5/5 Build, upload and tag: $dir"
  (cd "$root/$dir" && bundle exec fastlane "$channel" "$@")
}

if [[ "$platform" == android || "$platform" == all ]]; then
  run_lane android "$@"
fi
if [[ "$platform" == ios || "$platform" == all ]]; then
  if [[ "$(uname)" != Darwin ]]; then
    echo "iOS releases need a Mac with Xcode; skipping iOS." >&2
    if [[ "$platform" == ios ]]; then exit 1; fi
  else
    run_lane ios "$@"
  fi
fi

printf '\n\033[1;32m✓ Released. Push the release tag to GitHub: git push origin --tags\033[0m\n'

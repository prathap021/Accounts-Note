#!/usr/bin/env bash
# The project's checks, the same everywhere: GitHub runs them on every push
# and pull request (.github/workflows/tests.yml), and every release runs them
# first and stops if any fails (release.sh, the Fastlane lanes).
#
#   scripts/ci.sh [app|backend|all]     (default: all)
#
#   app      flutter analyze, flutter test
#   backend  Cloud Functions lint, build and tests, and the Firestore rules
#            tests, on the Firestore emulator (needs Node and Java)
#
# It never touches the git-ignored config: GitHub puts placeholders in place
# before calling it, and a release uses this machine's real files.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
part="${1:-all}"

step() { printf '\n\033[1m── %s\033[0m\n' "$*"; }

app() {
  step "App: dependencies"
  flutter pub get
  step "App: static analysis"
  flutter analyze
  step "App: unit and widget tests"
  flutter test ${CI:+--coverage}
}

backend() {
  step "Backend: dependencies"
  npm ci --prefix functions --no-audit --no-fund
  npm ci --prefix rules_test --no-audit --no-fund
  step "Backend: lint and build the Cloud Functions"
  npm --prefix functions run lint
  npm --prefix functions run build
  step "Backend: Functions and Firestore rules tests (Firestore emulator)"
  local firebase=(firebase)
  command -v firebase >/dev/null 2>&1 ||
    firebase=(npx --yes firebase-tools@15.35.0)
  "${firebase[@]}" emulators:exec --only firestore --project demo-accounts-note \
    "node --test functions/test/*.test.mjs && npm --prefix rules_test test"
}

case "$part" in
  app) app ;;
  backend) backend ;;
  all) app && backend ;;
  *)
    echo "Usage: $0 [app|backend|all]" >&2
    exit 64
    ;;
esac
step "All checks passed ($part)"

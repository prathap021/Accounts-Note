#!/usr/bin/env bash
# One-time setup for releasing Accounts Note from this machine with Fastlane.
# Safe to run again: it only does what is still missing.
#
#   ./scripts/setup-release.sh
#
# It installs Ruby and Bundler (asks for your password once, for apt), then
# Fastlane inside the project (android/vendor/bundle, git-ignored), checks
# that every key and local file a release needs is in place, and turns on
# the pre-commit hook that refuses to commit them. Nothing here is uploaded.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
ok() { printf '  ✓ %s\n' "$*"; }
todo() { printf '  ✗ %s\n' "$*"; missing=$((missing + 1)); }
missing=0

step "Ruby and Bundler"
if ! command -v ruby >/dev/null 2>&1 || ! command -v bundle >/dev/null 2>&1; then
  if [[ "$(uname)" == Darwin ]]; then
    command -v brew >/dev/null 2>&1 || {
      echo "Install Homebrew first: https://brew.sh" >&2
      exit 1
    }
    brew install ruby
    echo "Add Homebrew's Ruby to your PATH as brew printed above, then run this again."
    exit 0
  elif command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get install -y ruby-full ruby-bundler build-essential
  else
    echo "Install Ruby (3.x) and Bundler with your package manager, then run this again." >&2
    exit 1
  fi
fi
ok "$(ruby -v | cut -d' ' -f1-2), bundler $(bundle -v | awk '{print $NF}')"

step "Fastlane (installed inside the project, not system-wide)"
platforms=(android)
[[ "$(uname)" == Darwin ]] && platforms+=(ios)
for dir in "${platforms[@]}"; do
  (
    cd "$dir"
    bundle config set --local path vendor/bundle >/dev/null
    bundle install --quiet
  )
  ok "$dir: $(cd "$dir" && bundle exec fastlane --version 2>/dev/null | grep -oE 'fastlane [0-9.]+' | head -1)"
done

step "Local files a release needs (git-ignored, never committed)"
[[ -f android/key.properties ]] && ok "android/key.properties" ||
  todo "android/key.properties: the upload keystore's path and passwords (README, Release signing)"
if [[ -f android/key.properties ]]; then
  store=$(grep -E '^storeFile=' android/key.properties | cut -d= -f2-)
  if [[ -n "$store" && -f "$store" ]]; then
    chmod 600 "$store"
    ok "upload keystore at $store"
  else
    todo "the keystore named in key.properties ($store) is not there"
  fi
fi
[[ -f android/app/google-services.json ]] && ok "android/app/google-services.json" ||
  todo "android/app/google-services.json: run flutterfire configure"
[[ -f lib/firebase_options.dart ]] && ok "lib/firebase_options.dart" ||
  todo "lib/firebase_options.dart: run flutterfire configure"

if [[ ! -f android/fastlane/.env ]]; then
  cp android/fastlane/.env.example android/fastlane/.env
  echo "  Created android/fastlane/.env from the example; set PLAY_JSON_KEY_FILE in it."
fi
play_key=$(grep -E '^PLAY_JSON_KEY_FILE=' android/fastlane/.env | cut -d= -f2-)
play_key="${play_key/#\~/$HOME}"
if [[ -n "$play_key" && -f "$play_key" ]]; then
  chmod 600 "$play_key"
  ok "Play publishing key at $play_key"
else
  todo "Play publishing key not found at '${play_key:-unset}'. Create it: Google Cloud → IAM → Service accounts → play-publisher → Keys → Add key → JSON, save it there, and invite its email in Play Console with release permissions (README step 2)"
fi

if [[ "$(uname)" == Darwin ]]; then
  [[ -f ios/fastlane/.env ]] || {
    cp ios/fastlane/.env.example ios/fastlane/.env
    echo "  Created ios/fastlane/.env from the example; fill it in."
  }
  [[ -f ios/Runner/GoogleService-Info.plist ]] && ok "ios/Runner/GoogleService-Info.plist" ||
    todo "ios/Runner/GoogleService-Info.plist: run flutterfire configure"
fi

step "Keeping secrets out of git"
before_git_checks=$missing
git config core.hooksPath scripts/hooks
ok "pre-commit hook on: commits adding keys, .env files or passwords are refused"
for f in android/key.properties android/fastlane/.env ios/fastlane/.env \
         android/app/google-services.json ios/Runner/GoogleService-Info.plist \
         lib/firebase_options.dart firebase.json .firebaserc; do
  if git ls-files --error-unmatch "$f" >/dev/null 2>&1; then
    todo "$f is tracked by git; remove it from the index: git rm --cached $f"
  elif ! git check-ignore -q "$f"; then
    todo "$f is not git-ignored"
  fi
done
if (( missing == before_git_checks )); then
  ok "every local secret is git-ignored and untracked"
fi

step "Result"
if (( missing == 0 )); then
  echo "  All set. Release with:  ./release.sh beta   (or internal / release)"
else
  echo "  $missing item(s) above still to do; fix them and run this again."
  exit 1
fi

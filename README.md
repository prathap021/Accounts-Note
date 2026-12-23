# Accounts Note

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-3.x-blue.svg)](https://flutter.dev)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](CONTRIBUTING.md)
[![Tests](https://github.com/prathap021/Accounts-Note/actions/workflows/tests.yml/badge.svg)](https://github.com/prathap021/Accounts-Note/actions/workflows/tests.yml)

**Open-source** personal finance app to track income and expenses. Built with
**Flutter**, **Riverpod**, and **Cloud Firestore**.

<a href="https://play.google.com/store/apps/details?id=com.accountsnote.app"><img src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png" height="80" alt="Get it on Google Play"></a>

**Download:** [Accounts Note on Google Play](https://play.google.com/store/apps/details?id=com.accountsnote.app)

Anyone is welcome to use, fork, improve, and contribute.

Repository: [github.com/prathap021/Accounts-Note](https://github.com/prathap021/Accounts-Note)

---

## Screenshots

| Home | Add an entry | Activity | Reports |
|:---:|:---:|:---:|:---:|
| <img src="store/screenshots/01-home.png" width="200" alt="Home: the month's balance, income and spending"> | <img src="store/screenshots/02-add-entry.png" width="200" alt="Adding an expense: amount, category and details"> | <img src="store/screenshots/03-activity.png" width="200" alt="Activity: every entry, searchable"> | <img src="store/screenshots/04-reports.png" width="200" alt="Reports: income, expenses and savings for the period"> |
| **Export** | **Budgets** | **Accounts and cards** | **Dark theme** |
| <img src="store/screenshots/05-export.png" width="200" alt="Export a report as PDF, Excel or CSV"> | <img src="store/screenshots/06-budgets.png" width="200" alt="Budgets: monthly limits, overall or by category"> | <img src="store/screenshots/07-accounts.png" width="200" alt="Accounts and credit cards together"> | <img src="store/screenshots/08-dark.png" width="200" alt="Home in the dark theme"> |

These are the same images as on the Google Play listing. They show sample
data, made by `scripts/store_assets.py` from the screenshot tour in
`patrol_test/` (see [patrol_test/README.md](patrol_test/README.md)). All
Google Play listing assets (icon, feature graphic, phone and tablet
screenshots, promo video) live in [store/](store/).

---

## Features

- **Auth**: Google Sign-In, Sign in with Apple, email/password, session
  persistence, log out
- **Currencies**: every currency Google Play bills in, searchable. On first
  launch the app offers to use the phone's approximate location (once,
  and not saved) to pick the currency; otherwise it uses the phone's region
- **Updates and reviews**: Google Play in-app updates (in the background,
  with a restart prompt; blocking only for high-priority releases) and the
  store's in-app rating prompt, plus "Rate Accounts Note" and "Check for
  updates" in Settings
- **Transactions**: add/edit/delete income & expense, categories, notes,
  date/time, payment method, search, filters, swipe-to-delete, offline sync
- **Dashboard**: balance, monthly totals, category pie chart, recent activity
- **Budgets**: overall or per-category monthly budgets with progress warnings
- **Credit cards**: add any number of cards (name, colour, optional limit, and
  only the last 4 digits — never the full number), pick a card as the payment
  method when logging an expense, see each card's spend this month, and filter
  Activity by one card or all cards. Every filter shows its total, live in the
  filter sheet as you tap
- **Categories**: default seeded categories + custom icon/color categories
- **Subscriptions**: free accounts can add 30 transactions in total (not
  per day, and deleting one does not give it back), income and expense in
  any mix. After that, the user has to buy the one paid plan, Premium: 60 a day
  (1,800 a month) for $1 a month or $10 a year (₹99 / ₹999 in India).
  Bought through Google Play Billing or the App Store, verified by Cloud
  Functions, and enforced by the Firestore rules, so a modified app cannot get
  round the limits
- **Accounts, cards and transfers**: cash, bank, UPI and wallet accounts
  with opening and live balances; credit cards with what is outstanding on
  each and a Settle button for paying the bill; move money between accounts
  with transfers, which are neither income nor expense
- **Receipts**: attach a photo (camera or gallery) to any entry; stored
  compressed in `users/{uid}/receipts/{txId}` and fetched only when opened
- **App lock**: optional 4-digit PIN and fingerprint/face unlock; locks on
  launch and after 30 s in the background
- **Reports**: day/week/month/year or any custom period picked on a calendar
  (including past history), spending and income by category (tap one to see
  its entries), a trend chart, and export as PDF, Excel or CSV
- **Security**: per-user Firestore rules — users only access their own data
- **Offline**: Firestore unlimited local cache; syncs when back online
- **Design**: one design system in `lib/core/theme/app_theme.dart`: the
  logo's teal as the theme colour, with accents for meaning (green income,
  coral expenses, and each category in its own bright colour), a clean, light
  Home (the balance in large type, Expenses / Income pills, a 7-day
  spending chart, categories as coloured progress bars), soft-shadowed
  cards (hairlines in dark mode), pill toggles and
  chips, a floating rounded navigation bar, colour-coded settings, and
  light and dark themes. Type is Figtree, bundled in `assets/fonts/` (SIL
  Open Font License), so the app looks the same offline on first launch
- **Tests**: repository and model unit tests

---

## Architecture

```
Presentation (screens/widgets, features/*)
        │
Application/State (providers/*, Riverpod Notifiers)
        │
Domain (models/*)
        │
Data (data/repositories/*, Firestore/Auth SDKs)
```

- **Repository pattern**: only repositories talk to Firebase; they return
  `Result<T>` so the UI never handles raw exceptions
- **State**: Riverpod providers/notifiers for reads and actions
- **Firestore layout** (everything under the signed-in user):

```
users/{uid}
  ├─ profile fields
  ├─ transactions/{transactionId}
  ├─ categories/{categoryId}
  ├─ budgets/{budgetId}
  ├─ creditCards/{cardId}
  ├─ accounts/{accountId}        cash, bank, UPI and wallet accounts
  ├─ transfers/{transferId}      money moved between accounts
  ├─ receipts/{transactionId}    a receipt photo (bytes)
  ├─ recurringTransactions/{recurringId}
  ├─ settings/preferences
  ├─ notifications/{notificationId}
  ├─ usage/{yyyy-MM-dd}          entries added that day (daily limit)
  └─ importUsage/{yyyy-MM}       CSV rows imported that month (Cloud Functions only)

subscriptionLinks/{linkId}       which account owns each store subscription
                                 (Cloud Functions only)
```

---

## Folder structure

```
lib/
  core/           # constants, router, theme, utils
  models/         # Transaction, Category, Budget, AppUser
  data/repositories/
  providers/      # Riverpod
  features/       # splash, auth, dashboard, transactions, budgets, …
  widgets/
  main.dart
  firebase_options.dart          # gitignored — create locally
  firebase_options.dart.example  # placeholder
android/app/google-services.json.example
firebase.json.example
firestore.rules
firestore.indexes.json
test/
```

---

## Getting started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install)
- Android Studio / Xcode as needed
- A [Firebase](https://console.firebase.google.com) project

Run `flutter doctor` until your toolchain looks healthy.

### 1. Clone the repo

```bash
git clone https://github.com/prathap021/Accounts-Note.git
cd Accounts-Note
```

### 2. Connect your own Firebase project

Firebase keys are **not** in this open-source repo (on purpose).

1. Create a Firebase project
2. Enable **Authentication** (Google, Apple, Email/Password)
3. Enable **Cloud Firestore** (production mode)
4. Optionally enable Storage, Analytics, Crashlytics
5. From the project root:

```bash
dart pub global activate flutterfire_cli
flutterfire configure
```

That generates `lib/firebase_options.dart`,
`android/app/google-services.json`, and (on macOS)
`ios/Runner/GoogleService-Info.plist`.

6. Deploy rules and indexes:

```bash
npm install -g firebase-tools
firebase login
firebase init firestore   # use existing firestore.rules / firestore.indexes.json
firebase deploy --only firestore:rules,firestore:indexes
```

### 3. Platform sign-in setup

- **Google (Android)**: add debug/release SHA-1 and SHA-256 in Firebase →
  Project settings → your Android app, then re-download
  `google-services.json` so `oauth_client` is populated
- **Apple (iOS)**: in Xcode add the **Sign in with Apple** capability

### 4. Subscriptions (in-app purchases)

The paid plan is an auto-renewing subscription, monthly or yearly, with
these product ids, the same in both stores (they are defined in
`lib/models/subscription_plan.dart`, `firestore.rules` and
`functions/src/subscriptions.ts`, which must agree). The limit is one
allowance for income and expense together: per day on Premium, and 30 in
total on Free, counted in `users/{uid}/usage/lifetime`:

| Plan | Product id | India | Elsewhere | Transactions a day (a month) |
|---|---|---:|---:|---:|
| Premium | `accounts_note_premium_monthly` | ₹99 | $1 | 60 (1,800) |
| | `accounts_note_premium_yearly` | ₹999 | $10 | |

A year costs about ten months. Free accounts get 30 entries
in total, ever; CSV imports count against the same 30.
Earlier builds also sold Basic (50 a day) and Standard (100 a day); those
products stay in Play Console with their base plans deactivated, and the
server still recognises them, so an old purchase keeps working. The app
shows the store's own price for the buyer's country, so set the prices
there: in Play Console the India price and the USD base price that Play
converts for other countries (likewise per storefront in App Store
Connect). Until the
store answers, the app shows the list price: rupees when the user keeps
accounts in INR, dollars otherwise.

**Google Play**

1. In Play Console → Monetize → Subscriptions, create the two products:
   `accounts_note_premium_monthly` with a monthly auto-renewing base plan
   (`monthly`), `accounts_note_premium_yearly` with a yearly one (`yearly`).
   Activate the base plans.
2. Give the service account the Cloud Functions run as access in Play
   Console → Users and permissions, with "View financial data" and "Manage
   orders and subscriptions". It is `FUNCTIONS_SERVICE_ACCOUNT` in
   `functions/.env.PROJECT_ID` when set (this project uses
   `firebase-adminsdk-fbsvc@PROJECT_ID.iam.gserviceaccount.com`), otherwise
   `PROJECT_ID@appspot.gserviceaccount.com`. The functions use it to read
   purchases; no key file is needed. Without it, a purchase goes through in
   Play but the plan never switches on.
3. Real-time notifications: Play Console → Monetize → Monetization setup →
   topic `projects/PROJECT_ID/topics/play-billing-notifications`. Grant
   `google-play-developer-notifications@system.gserviceaccount.com` the Pub/Sub
   Publisher role on that topic (deploying the functions creates it).

**App Store**

1. In App Store Connect, create one subscription group with the two
   products, yearly above monthly, so moving from monthly to yearly is
   treated as an upgrade.
2. Create an In-App Purchase key (Users and Access → Integrations) and set:

```bash
# functions/.env
APPLE_IAP_KEY_ID=XXXXXXXXXX
APPLE_IAP_ISSUER_ID=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
APPLE_BUNDLE_ID=com.accountsnote.app
```

```bash
firebase functions:secrets:set APPLE_IAP_PRIVATE_KEY < SubscriptionKey_XXXXXXXXXX.p8
```

   Not shipping on iOS yet? Set the secret to `unset`; deploying needs it to
   exist, and iOS verification then reports that it is not set up.
3. App Store Server Notifications (V2): point both the production and sandbox
   URLs at the `appStoreNotifications` function's URL.
4. In Xcode, add the **In-App Purchase** capability.

**Deploy**

```bash
cd functions && npm install && cd ..
firebase deploy --only functions,firestore:rules
```

Two things that broke the first deploy, in case they come back:

- **`npm ci` fails in Cloud Build** ("package.json and package-lock.json
  … are not in sync", missing `@emnapi/*`): Cloud Build uses Node 22's
  npm 10, and a lock file written by npm 11 leaves those out. Regenerate it
  with `cd functions && npx npm@10 install`.
- **The app gets HTTP 403 from a callable function.** Firebase makes a
  callable public (the function checks the user itself) only when it is
  first created. If a create failed and a later deploy "updated" it, it
  stays private: delete it (`firebase functions:delete NAME`) and deploy
  again. Unauthenticated, a working callable answers "Sign in required."

The app's own check stops the user as soon as a limit is reached, even
offline. The Firestore rules are what enforce it: a new transaction is
accepted only in the same write as a +1 to that day's counter, within the
plan's limit, and the plan fields can only be written by the functions.
Entries made offline are accepted up to 3 days late.

**Backups** need one more secret, a long random string that signs backup
files (changing it later makes older files unimportable):

```bash
openssl rand -hex 32 > /tmp/k && \
  firebase functions:secrets:set BACKUP_SIGNING_KEY --data-file /tmp/k && rm /tmp/k
```

The signing and merging are tested on the Firestore emulator:

```bash
(cd functions && npm run build)
firebase emulators:exec --only firestore --project demo-accounts-note \
  "node --test functions/test/backup.test.mjs"
```

**Going live: if purchases do not work**

Live purchases need every one of these; any one missing breaks them:

- [ ] The functions are deployed. `firebase functions:list` must show
      `verifySubscription`, `refreshSubscription`, `playBillingNotifications`
      and `appStoreNotifications`. Without them the app cannot confirm a
      purchase, no plan is granted, and it retries on every launch.
- [ ] The new `firestore.rules` are deployed (same command), or uploads of
      new entries are checked against the old rules.
- [ ] A real package name. Google Play does not accept `com.example.*`:
      change `applicationId` in `android/app/build.gradle.kts` (and
      `AppLinks.androidPackage`, `PLAY_PACKAGE_NAME`), register that package
      in Firebase, and download the new `google-services.json`.
- [ ] A release signing key. Release builds are signed with the debug key
      today, which Play rejects. Create an upload keystore and point
      `signingConfigs` at it.
- [ ] The app uploaded to a Play track (internal testing is enough) with
      the `in_app_purchase` build, and the six products created and
      activated in Play Console with exactly the ids above.
- [ ] Testers added under Settings → License testing, and the test build
      installed from the Play testing link (not side-loaded) with that
      Google account signed in to the Play Store.
- [ ] Google Play Android Developer API enabled in the Firebase project's
      Google Cloud console, and the functions' service account invited in
      Play Console with financial and orders permissions (step 2 above).
      Without it `verifySubscription` answers "Could not reach Google Play".
- [ ] For the App Store: the Paid Apps agreement signed, the products ready
      for review, the API key secret set, and testing done with a sandbox
      account.

### 5. Run

```bash
flutter pub get
flutter run
```

### 6. Release build

```bash
flutter build apk --release
# or
flutter build appbundle --release
```

#### Release signing

Release builds are signed with an **upload key** whose details live in
`android/key.properties` (git-ignored, never committed):

```properties
storePassword=…
keyPassword=…
keyAlias=upload
storeFile=/absolute/path/to/accounts-note-upload.jks
```

`android/app/build.gradle.kts` reads that file; without it, release builds
fall back to the debug key so they still run locally. To make a key:

```bash
keytool -genkeypair -v -keystore ~/keystores/accounts-note-upload.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Back up the `.jks` file and its password somewhere safe (a password
manager). With Play App Signing, Google holds the real app-signing key and a
lost upload key can be reset through Play support, but it takes days.

After the first upload, add the SHA-1 and SHA-256 from Play Console →
**Protected with Play → Play Store protection → Protect app signing key**
(the **App signing key certificate**) to the Firebase Android app too, or
Google sign-in fails for users who install from Play (error 10).

Every upload to Play needs a new build number (the `+N` in `pubspec.yaml`),
even if an earlier upload was discarded. To put an existing build on another
track, use **Add from library** instead of uploading it again.

### 7. Tests

```bash
flutter test                                   # unit and widget tests
patrol test --dart-define-from-file=patrol_test/single_session.json
                                               # end-to-end, on a device
(cd rules_test && npm install)                 # once
firebase emulators:exec --only firestore --project demo-accounts-note \
  "npm --prefix rules_test test"               # Firestore rules
```

See [patrol_test/README.md](patrol_test/README.md) for the end-to-end suite.

### 8. Tests on GitHub, releases with Fastlane

**CI.** [tests.yml](.github/workflows/tests.yml) runs on every push to
`master` and every pull request. It runs [scripts/ci.sh](scripts/ci.sh):
`flutter analyze`, `flutter test`, the Cloud Functions lint, build and tests,
and the Firestore rules tests on the Firestore emulator. It needs no
secrets: CI uses placeholder Firebase settings from [ci/](ci/). Run the same
checks locally with `scripts/ci.sh` (or `scripts/ci.sh app` / `backend`).

**CD.** Releases are made from the maintainer's own machine with
[Fastlane](https://fastlane.tools), so **no secret is ever stored on GitHub**.
`./release.sh` is the pipeline; each stage stops the release if it fails:

| Stage | What it does |
|---|---|
| 1. Preflight | Only committed work is released (`ALLOW_DIRTY=1` overrides it for an internal test build). A production release must also be on `master` and identical to GitHub's, so what ships is what is public |
| 2. Checks | `scripts/ci.sh`: the very same checks GitHub runs. Nothing is built if one fails |
| 3. Build | The signed app bundle, then a check that it is signed with the upload key |
| 4. Upload | Google Play (and App Store Connect for iOS), with the release notes |
| 5. Tag | The released commit, e.g. `android-v1.0.0+6-internal`; push tags with `git push origin --tags` |

The Fastlane lanes run the checks themselves when called directly
(`bundle exec fastlane internal`), and skip them only when `release.sh` has
just run them for the same commit.
Everything a release needs stays on that machine, in git-ignored files:

| Local file | Holds |
|---|---|
| `android/key.properties` | the upload keystore's path and passwords (see "Release signing") |
| `android/fastlane/.env` | `PLAY_JSON_KEY_FILE`: path to the Play publishing key |
| `ios/fastlane/.env` | Apple team ID and the App Store Connect API key's ID, issuer and `.p8` path |
| `android/app/google-services.json`, `ios/Runner/GoogleService-Info.plist`, `lib/firebase_options.dart` | the Firebase settings (`flutterfire configure`) |

Keep the key files themselves (the `.jks`, the Play JSON key, the `.p8`)
outside the repository, for example in `~/keystores/`, and back them up.

#### One-time setup

Run `./scripts/setup-release.sh`. It installs Ruby and Bundler (asks for
your password once), installs Fastlane inside the project
(`android/vendor/bundle`, git-ignored), checks every local file and key below,
and turns on a **pre-commit hook** ([scripts/hooks/pre-commit](scripts/hooks/pre-commit))
that refuses any commit adding a keystore, key file, `.env`, Firebase config
or password. It lists anything still missing; run it again until it says
"All set". Commit the `Gemfile.lock` it creates, so every release uses the
same Fastlane.

What it checks for:

1. **Ruby and Fastlane**, as above.
2. **Play publishing key.** In Google Cloud (the Firebase project) → IAM →
   Service accounts, create one (e.g. `play-publisher`), add a JSON key and
   save it as `~/keystores/play-publisher.json`. In Play Console → **Users
   and permissions** → **Invite new users**, invite its email for this app
   with **Release apps to testing tracks** and **Release to production**.
3. **Android settings.** `cp android/fastlane/.env.example android/fastlane/.env`
   and set `PLAY_JSON_KEY_FILE`. While Play still lists the app as a draft
   (never published), also set `PLAY_RELEASE_STATUS=draft`.
4. **iOS settings** (a Mac with Xcode, an Apple Developer Program account):
   create the app `com.accountsnote.app` in App Store Connect; in **Users
   and Access → Integrations → App Store Connect API** create a key with the
   **Admin** role and download its `.p8`;
   `cp ios/fastlane/.env.example ios/fastlane/.env` and fill in the team ID,
   key ID, issuer ID and the `.p8` path. Xcode signs with that key, creating
   the certificate and profile itself.

#### Releasing

Update the release notes in
[distribution/whatsnew/whatsnew-en-US](distribution/whatsnew/whatsnew-en-US)
(Google Play's "What's new" and TestFlight's notes, at most 500 characters),
then from the project folder:

```bash
./release.sh internal               # Android → Play internal testing
./release.sh beta                   # Android → Play closed testing
./release.sh release                # Android → Play production
./release.sh beta all               # Android and iOS (TestFlight)
./release.sh release ios submit:true   # App Store, and submit for review
```

| Channel | Android (Google Play) | iOS |
|---|---|---|
| `internal` | internal testing | TestFlight, internal testers |
| `beta` | closed testing | TestFlight, plus the groups in `TESTFLIGHT_GROUPS` |
| `release` | production | App Store Connect (`submit:true` sends it for review) |

- **Version name:** from `pubspec.yaml`, or `version:1.2.0`.
- **Build number:** one above the highest the store already has (every Play
  track; the latest TestFlight build), or `build:7`. An upload can never
  repeat a number the store has seen.
- **Promote without rebuilding** (Android):
  `cd android && bundle exec fastlane promote from:internal to:alpha`
  (`to:production` for production).

Each run checks the local files first and stops with a clear message if one
is missing, so a release is never signed with the debug key by mistake. The
lanes are in [android/fastlane/Fastfile](android/fastlane/Fastfile) and
[ios/fastlane/Fastfile](ios/fastlane/Fastfile); `release.sh` runs them.

#### The backend (Firebase)

Deployed from the same machine with the Firebase CLI:
```bash
firebase deploy --only firestore:rules --project <project-id>
firebase deploy --only hosting --project <project-id>
firebase deploy --only functions --project <project-id>
```
Deploy the Firestore rules **before** releasing an app whose plan limits
changed: the rules are what enforce them, and entries past the old limit
would not sync until they match.

---

## Contributing

Contributions are welcome — bug fixes, features, docs, and tests.

1. Fork the repository
2. Create a branch: `git checkout -b feature/your-idea`
3. Make your changes and add/update tests when useful
4. Run `flutter analyze` and `flutter test`
5. Open a Pull Request describing **what** and **why**

Please read [CONTRIBUTING.md](CONTRIBUTING.md) for details.

Ideas that help a lot:

- Bug reports with steps to reproduce
- UI/UX polish and accessibility
- Extra export formats (e.g. PDF reports)
- Recurring transactions / FCM budget reminders (Cloud Functions)
- Better docs and translations

---

## Security & secrets

Do **not** commit:

- `lib/firebase_options.dart`
- `android/app/google-services.json`
- `ios/Runner/GoogleService-Info.plist`
- `firebase.json` / `.firebaserc`
- Keystores (`.jks` / `.keystore`) or `key.properties`
- `.env` or service-account JSON files

Use the `*.example` files as templates. See `.gitignore`.

---

## License

This project is open source under the [MIT License](LICENSE).

You are free to use, copy, modify, merge, publish, distribute, sublicense,
and/or sell copies of the software, provided the license and copyright
notice are included.

Copyright (c) 2026 prathap021

---

## Notes / roadmap

- Recurring transactions and scheduled push notifications are modeled in
  Firestore but need a Cloud Function (or similar) to send FCM
- PDF export dependencies (`pdf`, `printing`) are available; wire them
  similarly to CSV export in `reports_screen.dart` if you want formatted PDFs

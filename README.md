# Accounts Note

[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-3.x-blue.svg)](https://flutter.dev)
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](CONTRIBUTING.md)
[![Tests](https://github.com/prathap021/Accounts-Note/actions/workflows/tests.yml/badge.svg)](https://github.com/prathap021/Accounts-Note/actions/workflows/tests.yml)

**Open-source** personal finance app to track income and expenses. Built with
**Flutter**, **Riverpod**, and **Cloud Firestore**.

Anyone is welcome to use, fork, improve, and contribute.

Repository: [github.com/prathap021/Accounts-Note](https://github.com/prathap021/Accounts-Note)

---

## Screenshots

| Home | Add an entry | Activity |
|:---:|:---:|:---:|
| <img src="store/screenshots/01-home.png" width="240" alt="Home: the month's balance, income and spending"> | <img src="store/screenshots/02-add-entry.png" width="240" alt="Adding an income entry"> | <img src="store/screenshots/03-activity.png" width="240" alt="Activity: every entry, searchable"> |
| **Reports** | **Settings** | **Sign in** |
| <img src="store/screenshots/04-reports.png" width="240" alt="Reports: spending by category in a donut chart"> | <img src="store/screenshots/05-settings.png" width="240" alt="Profile and settings"> | <img src="store/screenshots/06-sign-in.png" width="240" alt="Sign in with Google or email"> |

Google Play listing assets (icon, feature graphic, phone and tablet
screenshots) live in [store/](store/).

---

## Features

- **Auth**: Google Sign-In, Sign in with Apple, email/password, session
  persistence, log out
- **Currencies**: every currency Google Play bills in, searchable. On first
  launch the app offers to use the phone's approximate location (once, on
  the device) to pick the currency; otherwise it uses the phone's region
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
- **Subscriptions**: free accounts can add 20 transactions a day, income and
  expense in any mix. Three plans raise that: Basic 50 a day (1,500 a month),
  Standard 100 (3,000) and Premium 300 (9,000), paid monthly (₹49 / ₹99 /
  ₹199 in India, $0.99 / $1.99 / $2.99 elsewhere) or yearly for about eight
  months (a saving of over 30%). Bought through Google Play Billing
  or the App Store, verified by Cloud Functions, and enforced by the
  Firestore rules, so a modified app cannot get round the limits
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

Each plan is an auto-renewing subscription, monthly or yearly, with these
product ids, the same in both stores (they are defined in
`lib/models/subscription_plan.dart`, `firestore.rules` and
`functions/src/subscriptions.ts`, which must agree). The limit is one
allowance per day for income and expense together:

| Plan | Product id | India | Elsewhere | Transactions a day (a month) |
|---|---|---:|---:|---:|
| Basic | `accounts_note_basic_monthly` | ₹49 | $0.99 | 50 (1,500) |
| | `accounts_note_basic_yearly` | ₹399 | $7.99 | |
| Standard | `accounts_note_standard_monthly` | ₹99 | $1.99 | 100 (3,000) |
| | `accounts_note_standard_yearly` | ₹799 | $15.99 | |
| Premium | `accounts_note_premium_monthly` | ₹199 | $2.99 | 300 (9,000) |
| | `accounts_note_premium_yearly` | ₹1,499 | $23.99 | |

Yearly costs about eight months (over 30% off). Free accounts get 20 a day. The app
shows the store's own price for the buyer's country, so set the prices
there: in Play Console the India price and the USD base price that Play
converts for other countries (likewise per storefront in App Store
Connect). Until the
store answers, the app shows the list price: rupees when the user keeps
accounts in INR, dollars otherwise.

**Google Play**

1. In Play Console → Monetize → Subscriptions, create the six products:
   each monthly one with a monthly auto-renewing base plan, each yearly one
   with a yearly base plan. Activate the base plans.
2. Give the Cloud Functions service account
   (`PROJECT_ID@appspot.gserviceaccount.com`) access in Play Console → Users
   and permissions, with "View financial data" and "Manage orders and
   subscriptions". The functions use it to read purchases; no key file is
   needed.
3. Real-time notifications: Play Console → Monetize → Monetization setup →
   topic `projects/PROJECT_ID/topics/play-billing-notifications`. Grant
   `google-play-developer-notifications@system.gserviceaccount.com` the Pub/Sub
   Publisher role on that topic (deploying the functions creates it).

**App Store**

1. In App Store Connect, create one subscription group with the six
   products, ordered Premium, Standard, Basic (highest first; within a plan,
   yearly above monthly), so moving between them is treated as an upgrade or
   downgrade.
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

### 8. CI/CD and deployment

Three GitHub Actions workflows live in [.github/workflows/](.github/workflows/):

| Workflow | Runs on | What it does |
|---|---|---|
| [tests.yml](.github/workflows/tests.yml) | every push to `master` and every pull request | `flutter analyze` and `flutter test`; lints, builds and tests the Cloud Functions and Firestore rules on the Firestore emulator |
| [release.yml](.github/workflows/release.yml) | a pushed version tag, or **Run workflow** | runs the tests, builds the Android app bundle and the iOS app, and publishes them to Google Play and App Store Connect, to the channel the tag names |
| [deploy-firebase.yml](.github/workflows/deploy-firebase.yml) | a push to `master` that touches `functions/`, `firestore.rules`, `firestore.indexes.json` or `hosting/`, or **Run workflow** | runs the tests, then deploys functions, Firestore rules and indexes, and Hosting |

The git-ignored config files (signing key, `google-services.json`,
`GoogleService-Info.plist`, `firebase_options.dart`, `firebase.json`,
`functions/.env.*`) are never in the repository: CI uses placeholders from
[ci/](ci/) for tests, and the release and deploy workflows restore the real
files from repository secrets at build time, then delete them.

#### The tag decides where a release goes

| Tag | Android | iOS |
|---|---|---|
| `v1.2.0-internal` | Google Play **internal testing** | **TestFlight** |
| `v1.2.0-beta` | Google Play **closed testing** | **TestFlight** |
| `v1.2.0` | Google Play **production** | **App Store Connect**, ready to submit for review |

The version name is the tag's number (`1.2.0`), whatever `pubspec.yaml`
says. The build number is set by CI (`1000 + run number`) and is the same on
both platforms, so it always goes up and never repeats one a store has seen.

#### Deploy steps

**A. One-time setup for Android**

1. In Google Cloud (the Firebase project), create a service account for
   publishing and download its JSON key. In Play Console → **Users and
   permissions** → **Invite new users**, invite its email with **Release apps
   to testing tracks** and **Release to production**.
2. Encode the files the build needs (`base64 -w0` on Linux, `base64 -i` on
   macOS), from the project folder:
   ```bash
   base64 -w0 /path/to/accounts-note-upload.jks          # ANDROID_KEYSTORE_BASE64
   base64 -w0 android/app/google-services.json           # GOOGLE_SERVICES_JSON_BASE64
   base64 -w0 lib/firebase_options.dart                  # FIREBASE_OPTIONS_DART_BASE64
   ```
3. In GitHub → **Settings → Secrets and variables → Actions → New repository
   secret**, add each secret in the table below marked "Android" or "both".
   Paste the publishing key's JSON as `PLAY_SERVICE_ACCOUNT_JSON`.
4. While Play still lists the app as a draft (never published), add the
   variable `PLAY_RELEASE_STATUS` = `draft`; remove it once it is published.

**B. One-time setup for iOS** (needs an Apple Developer Program account)

1. In App Store Connect, create the app with bundle ID `com.accountsnote.app`.
2. In **Users and Access → Integrations → App Store Connect API**, create a
   key with the **Admin** role (so Xcode can create the signing certificate
   and profile) and download its `.p8` file; note the Key ID and Issuer ID.
3. Add the iOS secrets from the table below; encode the files with
   `base64 -i AuthKey_XXXX.p8` and `base64 -i ios/Runner/GoogleService-Info.plist`.
   `APPLE_TEAM_ID` is on developer.apple.com → Membership.
4. Add the variable `IOS_RELEASES` = `true`. Until then, releases build and
   publish Android only.

**C. Every release**

1. Update the release notes in
   [distribution/whatsnew/whatsnew-en-US](distribution/whatsnew/whatsnew-en-US)
   (Google Play's "What's new", at most 500 characters, and the GitHub release
   text) and commit them.
2. Tag the commit and push the tag, starting with internal testing:
   ```bash
   git tag v1.2.0-internal
   git push origin v1.2.0-internal
   ```
3. Watch the run in the **Actions** tab. It runs the tests first; Android
   lands on the track the tag names, iOS in TestFlight, and a GitHub release
   is created (a pre-release for internal and beta).
4. When the build is good, release it wider with a new tag on the same or a
   later commit: `v1.2.0-beta` for closed testing, then `v1.2.0` for
   production. Each run gets its own build number.
5. For iOS production, open App Store Connect, pick the build on the
   version page and **Submit for Review**.

**Actions → Release → Run workflow** does the same without a tag: pick the
channel and, optionally, the version (default: `pubspec.yaml`) and the build
number (default: `1000 + run number`). A build number typed here must be
higher than every build already uploaded to the store.

**D. The backend (Firebase)**

Pushing to `master` a change under `functions/`, `firestore.rules`,
`firestore.indexes.json` or `hosting/` deploys it automatically after the
tests pass (needs the three "deploy" secrets below). To deploy by hand:
```bash
firebase deploy --only firestore:rules --project <project-id>
firebase deploy --only hosting --project <project-id>
firebase deploy --only functions --project <project-id>
```
Deploy the Firestore rules **before** releasing an app whose plan limits
changed: the rules are what actually enforce them, and entries past the old
limit would not sync until they match.

#### Secrets and variables

Settings → Secrets and variables → Actions. Values ending in `_BASE64` are
the file's contents, base64-encoded.

| Secret | Used by | Value |
|---|---|---|
| `ANDROID_KEYSTORE_BASE64` | release (Android) | the upload keystore (`.jks`) |
| `ANDROID_KEYSTORE_PASSWORD` | release (Android) | its store password |
| `ANDROID_KEY_PASSWORD` | release (Android) | its key password |
| `ANDROID_KEY_ALIAS` | release (Android) | its alias (`upload`) |
| `GOOGLE_SERVICES_JSON_BASE64` | release (Android) | `android/app/google-services.json` |
| `PLAY_SERVICE_ACCOUNT_JSON` | release (Android) | the publishing service account's JSON key (step A1) |
| `FIREBASE_OPTIONS_DART_BASE64` | release (both) | `lib/firebase_options.dart` |
| `GOOGLE_SERVICE_INFO_PLIST_BASE64` | release (iOS) | `ios/Runner/GoogleService-Info.plist` |
| `APPLE_TEAM_ID` | release (iOS) | the 10-character Team ID |
| `APP_STORE_CONNECT_KEY_ID` | release (iOS) | the API key's Key ID (step B2) |
| `APP_STORE_CONNECT_ISSUER_ID` | release (iOS) | the Issuer ID (step B2) |
| `APP_STORE_CONNECT_KEY_P8_BASE64` | release (iOS) | the API key's `.p8` file |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | deploy | key of a deployer service account in the Firebase project (roles: Firebase Admin, Cloud Functions Admin, Service Account User, Secret Manager Viewer, Artifact Registry Writer, Cloud Build Editor) |
| `FIREBASE_JSON_BASE64` | deploy | `firebase.json` |
| `FUNCTIONS_ENV_BASE64` | deploy | `functions/.env.<project-id>` |

| Variable | Value |
|---|---|
| `IOS_RELEASES` | `true` to build and upload iOS too |
| `PLAY_RELEASE_STATUS` | `draft` while the app has never been published on Google Play |

iOS signing needs no certificates or profiles in the repository: Xcode signs
for the App Store with the API key (`-allowProvisioningUpdates`), creating or
fetching the distribution certificate and profile itself.

The release and deploy jobs run in the `play-store`, `app-store` and
`firebase-production` environments; add required reviewers to those in
Settings → Environments to approve each release by hand.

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

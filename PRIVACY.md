# Accounts Note privacy policy

_Last updated: 19 December 2026_

Accounts Note ("the app") is a personal income and expense tracker,
published by Prathap A. This policy explains what the app stores, where, why,
and the choices you have.

## What the app stores

- **Your account**: your email address, display name and profile photo,
  from the sign-in you choose (email and password, Google or Apple). Handled
  by Firebase Authentication.
- **Your ledger**: the transactions, categories, budgets, recurring
  entries, accounts (a name, a type and an opening balance) and transfers
  between them that you enter. Stored on your phone and in your own area of
  Google Cloud Firestore, so they sync between your devices. No one else's
  account can read them.
- **Credit cards**: a name, a colour, an optional limit and at most the last
  four digits. The full card number, expiry date and CVV are never asked for
  or stored.
- **Receipt photos**: a photo you choose to attach to an entry, from the
  camera or gallery, stored with your ledger. The app only opens the camera
  or gallery when you ask it to.
- **Daily entry counts**: how many entries you add each day, to apply your
  plan's limit.
- **Your subscription**: the plan you bought and when it renews or ends, as
  confirmed by Google Play or the App Store. Payment details stay with the
  store; the app never sees them.
- **Feedback you send**: the message you type in Send feedback, its type,
  your account ID, the app version and your phone type (Android or iPhone), and
  your email address only if you leave "Include my email" on. It is used to fix
  problems and reply to you. Your entries are never included.
- **Referral codes**: a short code made for your account, who referred you if
  you entered a friend's code, how many friends joined with yours and how many
  of them bought a plan, to give you the free year you earn.
- **Settings**: currency, theme, reminders, the month start day and similar
  preferences, on your phone.

## Location

When you first open the app it offers to use your **approximate location
once** to choose your currency. To find which country you are in, your phone's
address lookup service may send that location to Google (on Android) or Apple
(on iPhone). The app keeps only the currency: it does not save your location,
store it on its servers or link it to your account. You can decline, and the
app uses your phone's region setting instead.

## Data that stays on your phone

- **App lock**: if you set a PIN, only a salted, one-way hash of it is kept,
  on your phone. Fingerprint or face unlock is handled entirely by your
  phone; the app never receives your biometric data.
- **Reminders**: daily, bill and budget reminders are scheduled on your
  phone as local notifications.

## Files you import or export

- **CSV import** and **report exports** (PDF and Excel) work on files you
  choose. An imported file's rows are sent to the app's server only to be
  added to your ledger; the file itself is not kept.

## Diagnostics

The app uses Firebase Crashlytics to report crashes and Firebase Analytics
for anonymous usage statistics. These contain no ledger data.

## How your data is used and shared

Your data is used only to run the app's features for you. It is not sold,
rented or used for advertising, and the app shows no ads.

It is processed by these service providers, only to provide the app:

- **Google** (Firebase Authentication, Cloud Firestore, Cloud Functions,
  Crashlytics, Analytics, Google Play) for sign-in, storage, sync, imports,
  crash reports, purchases and the one-time country lookup on Android.
- **Apple** (Sign in with Apple, App Store) for sign-in, purchases and the
  one-time country lookup on iPhone.

Data is encrypted in transit (HTTPS) and at rest on Google's servers.

## Keeping and deleting your data

Your data is kept while your account exists. Settings → **Clear all data**
removes every transaction, category, card, account, budget and receipt from
your phone and the cloud at once. To have your account itself deleted, email
the address below; it will be deleted with all its data within 30 days.

## Children

The app is not directed at children under 13 and does not knowingly collect
data from them.

## Changes

If this policy changes, the new version is posted here with a new "Last
updated" date.

## Contact

Prathap A — selflearner.dev@gmail.com

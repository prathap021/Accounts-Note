# Closed testing: the 14 days to production

Google Play lets a new personal developer account publish to production only
after a **closed test with at least 12 testers opted in for 14 days in a
row**. This is the checklist for Accounts Note.

## How it is set up

| What | Where | Value |
|---|---|---|
| Closed test track | Play Console → Test and release → Testing → Closed testing | "Closed testing - Alpha" |
| Testers | that track → Testers tab → Google Groups | `testers-community@googlegroups.com` (Testers Community, paid Starter plan) |
| Countries | that track → Countries / regions | 178 (all) |
| Opt-in link for testers | that track → Testers tab → "Join on the web" | `https://play.google.com/apps/testing/com.accountsnote.app` |
| Your own test installs | Internal testing → Testers tab | email list "Family Gmails", link `https://play.google.com/apps/internaltest/4701557522967946043` |
| Free test purchases | Play Console → Manage account → License testing | email list "Family Gmails" (test card, never charged) |

Testers do not need to buy anything. The free plan is enough for the test.

## Status (December 5, 2026)

- Closed test: **build 9** (1.0.0), live, testers group added, 178 countries.
- Testers Community: submitted December 5, Starter plan (15 testers, a
  16-day program). Testing starts within a few hours of submission.
- Tester instructions are filled in on Testers Community → the app →
  **Instructions** (what to try each day; no test account needed; free plan
  only).

## The plan, day by day

Testers Community runs **16 days** so that Google's **14 days with 12+
testers** is met even if a few testers join late. They also ask for **2–3 app
updates** during the test: Google looks for an app that was improved from
tester feedback.

| Day | Date (approx.) | What you do |
|---|---|---|
| 0 | Dec 5 | Submitted. Wait for testers to join (a few hours) |
| 1 | Dec 6 | Dashboard shows "N testers currently opted-in": should reach 12+ |
| 1–16 | daily | The 2-minute check below |
| ~5 | Dec 10 | **Update 1**: fix anything from feedback or vitals, release (see below) |
| ~10 | Dec 15 | **Update 2**: another small fix or improvement |
| ~14 | Dec 19 | Optional **update 3** |
| 15 | Dec 20 | Google's 14 days are complete: Dashboard → **Apply for production** turns on |
| 16 | Dec 21 | Testers Community: Reports tab → download the **Production Access Report**; use it to answer Google's questions, then apply |

## Every day, takes 2 minutes

- Play Console → **Dashboard**: "testers currently opted-in" must stay **12 or
  more**. The 14 days count only while it does; if it drops below 12 the
  count starts again. If it drops, message Testers Community support.
- Monitor and improve → **Android vitals** → Crashes and ANRs: fix anything
  new (see "Shipping a fix" below).
- Monitor and improve → **Testing feedback**, and Testers Community → the app
  → **Reports**: read what testers found and write down what you change. You
  need this for the production questions.
- Do **not** pause the closed track, remove the Google Group, remove countries,
  or change the tester list during the test.

## Shipping a fix during the test

Updating the build does not restart the 14 days.

```bash
# from the project root, with the change committed
./release.sh internal                                   # checks, build, upload, tag
# install it from the internal link on your phone and try it, then:
cd android && bundle exec fastlane promote from:internal to:alpha
cd .. && git push origin master --tags
```

Google reviews the closed-test update (usually a few hours). Testers get it
as a normal Play update.

## Day 14+: apply for production

1. Dashboard → **Apply for production** becomes clickable.
2. Answer the questions. Testers Community provides draft answers; check them
   against what really happened. Keep them honest and specific:
   - how you recruited testers (a testing service plus friends and family),
   - what feedback you got and what you changed (list the builds and fixes),
   - why the app is ready (crash-free in vitals, sign-in, sync, reports,
     subscriptions tested).
3. Google replies in up to about 7 days. After approval, release to
   production with `./release.sh release` (it must be run on `master`, pushed).

## Before production: one-time checks

- [ ] Firebase project on the **Blaze** plan (Firebase console → Usage and
      billing → Modify plan). Cloud Functions only run on Blaze; without it
      they answer "500 Server Error", purchases go through in Play but
      Premium never switches on, and `firebase deploy --only functions`
      fails with "Extensions require the Blaze plan". Then redeploy:
      `firebase deploy --only functions --project accounts-note-4ae3d`.
- [ ] Prices in Play Console → Monetize → Subscriptions: Premium (Monthly)
      $1 (India ₹90), Premium (Yearly) $10 (India ₹900). Basic and Standard
      base plans deactivated.
- [ ] Subscriptions verify on the server: buy a plan with a license-test
      account; the plan card must change from Free to the plan. If it stays
      Free, the service account used by Cloud Functions
      (`firebase-adminsdk-fbsvc@accounts-note-4ae3d.iam.gserviceaccount.com`)
      needs Play Console → Users and permissions → Invite new users, with
      account permissions **View financial data** and **Manage orders and
      subscriptions**. It can take up to 24 hours to take effect.
- [ ] Store listing, screenshots, privacy policy and data safety are complete
      (Dashboard shows no open tasks).
- [ ] The app signing key's SHA-1 and SHA-256 are in Firebase → Project
      settings → Android app (they are, as of build 7).

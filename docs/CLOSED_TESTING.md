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

## Day 0: start

1. Make sure the closed track shows the latest build as **Available to
   selected testers** (Publishing overview shows no "Changes in review").
2. In Testers Community → Submit App, submit Accounts Note with the opt-in link
   above. This uses your one credit.
3. Within about 6 hours their testers join. Check Play Console → Dashboard →
   "Apply for access to production": it shows **"N testers currently
   opted-in"**.

## Days 1–14: once a day, takes 2 minutes

- Dashboard: the opted-in count must stay **12 or more**. The 14 days count
  only while it does; if it drops below 12 the count starts again.
- Monitor and improve → **Android vitals** → Crashes and ANRs: fix anything
  new (see "Shipping a fix" below).
- Monitor and improve → **Testing feedback** and Testers Community's
  dashboard: read the reports, note what you change. You will need this for
  the production questions.
- Do **not** pause the closed track, remove the Google Group, or remove
  countries during the 14 days.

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

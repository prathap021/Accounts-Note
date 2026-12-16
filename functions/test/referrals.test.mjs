// Referrals, against the Firestore emulator.
//
// From the repo root:
//   cd functions && npm run build && cd .. && \
//   firebase emulators:exec --only firestore --project demo-accounts-note \
//     "node --test functions/test/*.test.mjs"

import {after, before, beforeEach, describe, test} from "node:test";
import assert from "node:assert/strict";
import {createRequire} from "node:module";
import {initializeApp, getApps} from "firebase-admin/app";
import {getFirestore, Timestamp} from "firebase-admin/firestore";

const require = createRequire(import.meta.url);
const ref = require("../lib/referrals.js");

let db;
const DAY = 24 * 60 * 60 * 1000;
const NOW = new Date("2026-12-16T10:00:00Z");

// There is no Authentication emulator here: say when each account signed up.
let signedUp = {};

before(() => {
  if (getApps().length === 0) initializeApp({projectId: "demo-accounts-note"});
  db = getFirestore();
  ref.setAccountLookup(async (uid) => signedUp[uid] ?? new Date());
});

after(async () => {
  await Promise.all(getApps().map((a) => a.delete()));
});

const ctx = (uid, verified = true) => ({
  auth: {uid, token: {email_verified: verified}},
});
const call = (fn, data, context) => fn.run(data, context);
const user = async (uid) => (await db.doc(`users/${uid}`).get()).data();

// Other test files share this emulator and run at the same time, so only
// this file's own accounts are touched.
const ACCOUNTS = ["asha", "ben", "cy"].map((n) => `ref-${n}`);

beforeEach(async () => {
  signedUp = {};
  for (const uid of ACCOUNTS) {
    const codes = await db.collection("referralCodes").where("uid", "==", uid).get();
    await Promise.all(codes.docs.map((d) => d.ref.delete()));
    await db.doc(`referrals/${uid}`).delete();
    await db.doc(`users/${uid}`).set({email: `${uid}@example.com`});
  }
});

describe("codes", () => {
  test("a code is eight unambiguous characters, and typing it loosely works", () => {
    const code = ref.newCode();
    assert.match(code, /^[A-HJKMNP-Z2-9]{8}$/);
    assert.equal(ref.normalizeCode(` ${code.slice(0, 4).toLowerCase()}-${code.slice(4)} `), code);
    assert.equal(ref.normalizeCode("SHORT"), null);
    assert.equal(ref.normalizeCode("ABCDEFG0"), null, "0 is never in a code");
    assert.equal(ref.normalizeCode(42), null);
  });

  test("getReferralCode makes one code per account and returns it again", async () => {
    const first = await call(ref.getReferralCode, {}, ctx("ref-asha"));
    const second = await call(ref.getReferralCode, {}, ctx("ref-asha"));
    assert.equal(first.code, second.code);
    assert.equal(first.days, 365);
    assert.equal((await db.doc(`referralCodes/${first.code}`).get()).data().uid, "ref-asha");
    assert.equal((await user("ref-asha")).referralCode, first.code);
  });

  test("it needs a signed-in caller", async () => {
    await assert.rejects(() => call(ref.getReferralCode, {}, {}), /Sign in/);
  });
});

describe("the grant", () => {
  test("a free account gets 30 days of non-renewing Premium", () => {
    const g = ref.referralGrant({}, NOW, 30);
    assert.equal(g.subscriptionPlan, "premium");
    assert.equal(g.subscriptionStatus, "canceled");
    assert.equal(g.subscriptionPlatform, "referral");
    assert.equal(g.subscriptionAutoRenewing, false);
    assert.equal(g.subscriptionExpiresAt.toDate().getTime(), NOW.getTime() + 30 * DAY);
  });

  test("a running referral month stacks", () => {
    const g = ref.referralGrant({
      subscriptionStatus: "canceled",
      subscriptionPlatform: "referral",
      subscriptionExpiresAt: Timestamp.fromDate(new Date(NOW.getTime() + 10 * DAY)),
    }, NOW, 30);
    assert.equal(g.subscriptionExpiresAt.toDate().getTime(), NOW.getTime() + 40 * DAY);
  });

  test("an account that pays is left alone", () => {
    assert.equal(ref.referralGrant({
      subscriptionStatus: "active",
      subscriptionPlatform: "android",
      subscriptionExpiresAt: Timestamp.fromDate(new Date(NOW.getTime() + 5 * DAY)),
    }, NOW), null);
  });

  test("an ended plan is replaced from now", () => {
    const g = ref.referralGrant({
      subscriptionStatus: "active",
      subscriptionPlatform: "android",
      subscriptionExpiresAt: Timestamp.fromDate(new Date(NOW.getTime() - DAY)),
    }, NOW, 30);
    assert.equal(g.subscriptionExpiresAt.toDate().getTime(), NOW.getTime() + 30 * DAY);
  });
});

describe("redeeming", () => {
  const codeOf = async (uid) => (await call(ref.getReferralCode, {}, ctx(uid))).code;

  const bought = (days = 20) => ({
    subscriptionPlan: "premium",
    subscriptionStatus: "active",
    subscriptionPlatform: "android",
    subscriptionExpiresAt: Timestamp.fromDate(new Date(Date.now() + days * DAY)),
  });

  test("a friend joining earns nothing, for either side", async () => {
    const code = await codeOf("ref-asha");
    const result = await call(ref.redeemReferral, {code}, ctx("ref-ben"));
    assert.equal(result.joined, true);

    const ben = await user("ref-ben");
    const asha = await user("ref-asha");
    assert.equal(ben.referredBy, "ref-asha");
    assert.equal(ben.subscriptionPlatform, undefined, "the friend gets no month");
    assert.equal(asha.referralCount, 1);
    assert.equal(asha.referralPaid ?? 0, 0, "joining is not buying");
    assert.equal(asha.subscriptionPlatform, undefined);
    assert.equal((await db.doc("referrals/ref-ben").get()).data().referrer, "ref-asha");

    const other = await codeOf("ref-cy");
    await assert.rejects(
      () => call(ref.redeemReferral, {code: other}, ctx("ref-ben")),
      /already used/);
  });

  test("a purchase by an invited friend counts once", async () => {
    await call(ref.redeemReferral, {code: await codeOf("ref-asha")}, ctx("ref-ben"));
    await db.doc("users/ref-ben").set(bought(), {merge: true});

    await ref.creditReferrerForPurchase("ref-ben");
    await ref.creditReferrerForPurchase("ref-ben");
    await ref.creditReferrerForPurchase("ref-ben");

    const asha = await user("ref-asha");
    assert.equal(asha.referralPaid, 1);
    assert.equal(asha.subscriptionPlatform, undefined, "one buyer is not enough");
    assert.equal((await user("ref-ben")).referralConverted, true);
  });

  test("a buyer nobody invited credits no one", async () => {
    await db.doc("users/ref-cy").set(bought(), {merge: true});
    await ref.creditReferrerForPurchase("ref-cy");
    assert.equal((await user("ref-asha")).referralPaid, undefined);
  });

  test("a friend who bought before entering the code counts at once", async () => {
    await db.doc("users/ref-ben").set(bought(), {merge: true});
    await call(ref.redeemReferral, {code: await codeOf("ref-asha")}, ctx("ref-ben"));
    const asha = await user("ref-asha");
    assert.equal(asha.referralCount, 1);
    assert.equal(asha.referralPaid, 1);
    assert.equal((await user("ref-ben")).referralConverted, true);
    // The friend's own plan is untouched.
    assert.equal((await user("ref-ben")).subscriptionPlatform, "android");
  });

  test("the seventh paying friend earns a year", async () => {
    await call(ref.redeemReferral, {code: await codeOf("ref-asha")}, ctx("ref-ben"));
    await db.doc("users/ref-asha").set({referralPaid: 6}, {merge: true});
    await db.doc("users/ref-ben").set(bought(), {merge: true});
    await ref.creditReferrerForPurchase("ref-ben");

    const asha = await user("ref-asha");
    assert.equal(asha.referralPaid, 7);
    assert.equal(asha.referralRewards, 1);
    assert.equal(asha.subscriptionPlatform, "referral");
    const days = (asha.subscriptionExpiresAt.toDate() - Date.now()) / DAY;
    assert.ok(days > 364.9 && days <= 365, `about a year, got ${days}`);
  });

  test("the fourteenth stacks another year onto a running one", async () => {
    await call(ref.redeemReferral, {code: await codeOf("ref-asha")}, ctx("ref-ben"));
    await db.doc("users/ref-asha").set({
      referralPaid: 13,
      referralRewards: 1,
      subscriptionPlan: "premium",
      subscriptionStatus: "canceled",
      subscriptionPlatform: "referral",
      subscriptionExpiresAt: Timestamp.fromDate(new Date(Date.now() + 100 * DAY)),
    }, {merge: true});
    await db.doc("users/ref-ben").set(bought(), {merge: true});
    await ref.creditReferrerForPurchase("ref-ben");

    const asha = await user("ref-asha");
    assert.equal(asha.referralRewards, 2);
    const days = (asha.subscriptionExpiresAt.toDate() - Date.now()) / DAY;
    assert.ok(days > 464.9, `stacked, got ${days}`);
  });

  test("a paying referrer keeps their plan; the year is kept for later", async () => {
    await db.doc("users/ref-asha").set({
      referralPaid: 6,
      ...bought(5),
      subscriptionLinkId: "link1",
    }, {merge: true});
    await call(ref.redeemReferral, {code: await codeOf("ref-asha")}, ctx("ref-ben"));
    await db.doc("users/ref-ben").set(bought(), {merge: true});
    await ref.creditReferrerForPurchase("ref-ben");

    let asha = await user("ref-asha");
    assert.equal(asha.subscriptionPlatform, "android");
    assert.equal(asha.subscriptionLinkId, "link1");
    assert.equal(asha.referralOwed, 1);
    assert.equal(asha.referralRewards ?? 0, 0);

    // The paid plan ends; opening Invite friends gives the year.
    await db.doc("users/ref-asha").set({
      subscriptionExpiresAt: Timestamp.fromDate(new Date(Date.now() - DAY)),
    }, {merge: true});
    const info = await call(ref.getReferralCode, {}, ctx("ref-asha"));
    assert.equal(info.rewards, 1);
    asha = await user("ref-asha");
    assert.equal(asha.subscriptionPlatform, "referral");
    assert.equal(asha.referralOwed, 0);
    const days = (asha.subscriptionExpiresAt.toDate() - Date.now()) / DAY;
    assert.ok(days > 364.9, `a year, got ${days}`);
  });

  test("after three free years, more buyers still count but earn nothing", async () => {
    await call(ref.redeemReferral, {code: await codeOf("ref-asha")}, ctx("ref-ben"));
    await db.doc("users/ref-asha").set(
      {referralPaid: 20, referralRewards: ref.MAX_REWARDS}, {merge: true});
    await db.doc("users/ref-ben").set(bought(), {merge: true});
    await ref.creditReferrerForPurchase("ref-ben");
    const asha = await user("ref-asha");
    assert.equal(asha.referralPaid, 21);
    assert.equal(asha.referralRewards, ref.MAX_REWARDS);
    assert.equal(asha.subscriptionPlatform, undefined);
  });

  test("not your own code, and not an unverified email", async () => {
    const code = await codeOf("ref-asha");
    await assert.rejects(() => call(ref.redeemReferral, {code}, ctx("ref-asha")), /own code/);
    await assert.rejects(() => call(ref.redeemReferral, {code}, ctx("ref-ben", false)), /Confirm your email/);
  });

  test("an unknown or malformed code is refused", async () => {
    await assert.rejects(() => call(ref.redeemReferral, {code: "ZZZZZZZZ"}, ctx("ref-ben")), /No one has/);
    await assert.rejects(() => call(ref.redeemReferral, {code: "nope"}, ctx("ref-ben")), /does not look right/);
  });

  test("referring someone back is refused", async () => {
    await call(ref.redeemReferral, {code: await codeOf("ref-asha")}, ctx("ref-ben"));
    const back = await codeOf("ref-ben");
    await assert.rejects(
      () => call(ref.redeemReferral, {code: back}, ctx("ref-asha")),
      /someone you referred/);
  });

  test("only new accounts can claim a code", async () => {
    const code = await codeOf("ref-asha");
    signedUp["ref-ben"] = new Date(Date.now() - 30 * DAY);
    await assert.rejects(
      () => call(ref.redeemReferral, {code}, ctx("ref-ben")),
      /new accounts/);
    assert.equal((await user("ref-ben")).referredBy, undefined);

    signedUp["ref-ben"] = new Date(Date.now() - 3 * DAY);
    await call(ref.redeemReferral, {code}, ctx("ref-ben"));
    assert.equal((await user("ref-ben")).referredBy, "ref-asha");
  });

  test("a code whose owner closed their account is dead", async () => {
    const code = await codeOf("ref-asha");
    await db.doc("users/ref-asha").delete();
    await assert.rejects(
      () => call(ref.redeemReferral, {code}, ctx("ref-ben")), /No one has/);
  });

  test("ten wrong guesses pause the account for the day", async () => {
    for (let i = 0; i < ref.MAX_MISSES; i++) {
      await assert.rejects(
        () => call(ref.redeemReferral, {code: "ZZZZZZZZ"}, ctx("ref-ben")),
        /No one has/);
    }
    const good = await codeOf("ref-asha");
    await assert.rejects(
      () => call(ref.redeemReferral, {code: good}, ctx("ref-ben")),
      /Too many wrong codes/);
    assert.equal((await user("ref-ben")).referredBy, undefined);
  });

  test("a malformed code also counts as a miss", async () => {
    await assert.rejects(
      () => call(ref.redeemReferral, {code: "nope"}, ctx("ref-ben")),
      /does not look right/);
    assert.equal((await user("ref-ben")).referralFailures, 1);
  });
});

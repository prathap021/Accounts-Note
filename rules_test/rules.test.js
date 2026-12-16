// Firestore security rules: entry limits (30 in total on Free, a daily limit
// on paid plans) and server-owned plan fields.
//
// Run from the repo root (starts the emulator, runs, stops it):
//   firebase emulators:exec --only firestore --project demo-accounts-note \
//     "npm --prefix rules_test test"

import {readFileSync} from "node:fs";
import {after, before, beforeEach, describe, test} from "node:test";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  Bytes,
  Timestamp,
  deleteDoc,
  doc,
  getDoc,
  increment,
  serverTimestamp,
  setDoc,
  updateDoc,
  writeBatch,
} from "firebase/firestore";

const UID = "asha";
const IST = 330; // UTC+05:30, in minutes

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-accounts-note",
    firestore: {
      rules: readFileSync(new URL("../firestore.rules", import.meta.url), "utf8"),
    },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await seed(`users/${UID}`, {email: "asha@example.com"});
});

const db = () => env.authenticatedContext(UID).firestore();

async function seed(path, data) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), path), data);
  });
}

/** yyyy-MM-dd for [date] shifted by [offset] minutes, as the app computes it. */
function usageDay(date, offset) {
  const local = new Date(date.getTime() + offset * 60000);
  return local.toISOString().slice(0, 10);
}

function entry(type, {createdAt = new Date(), offset = IST} = {}) {
  return {
    type,
    amount: 120,
    categoryId: "food",
    categoryName: "Food",
    date: Timestamp.fromDate(createdAt),
    createdAt: Timestamp.fromDate(createdAt),
    updatedAt: Timestamp.fromDate(createdAt),
    createdTzOffsetMinutes: offset,
  };
}

/**
 * Uploads a new entry the way the app does: the transaction, its day's
 * counter bump and the lifetime counter bump in one batch. The options that
 * game a bump (bumpType, by, lastTxId) apply to both counters.
 */
function addCounted(firestore, id, type, opts = {}) {
  const tx = {...entry(type, opts), ...(opts.override ?? {})};
  const day = opts.day ?? usageDay(tx.createdAt.toDate(), tx.createdTzOffsetMinutes);
  const bump = {
    [opts.bumpType ?? type]: increment(opts.by ?? 1),
    lastTxId: opts.lastTxId ?? id,
    updatedAt: serverTimestamp(),
  };
  const batch = writeBatch(firestore);
  batch.set(doc(firestore, `users/${UID}/transactions/${id}`), tx, {merge: true});
  if (opts.bump !== false) {
    batch.set(doc(firestore, `users/${UID}/usage/${day}`), bump, {merge: true});
  }
  if (opts.bump !== false && opts.lifetime !== false) {
    batch.set(doc(firestore, LIFETIME), bump, {merge: true});
  }
  return batch.commit();
}

const LIFETIME = `users/${UID}/usage/lifetime`;

function today(offset = IST) {
  return usageDay(new Date(), offset);
}

function plan(name, {status = "active", days = 20} = {}) {
  return {
    email: "asha@example.com",
    subscriptionPlan: name,
    subscriptionStatus: status,
    subscriptionExpiresAt: Timestamp.fromDate(new Date(Date.now() + days * 864e5)),
  };
}

describe("free plan", () => {
  test("allows 30 entries in total in any mix, and refuses the 31st", async () => {
    for (let i = 1; i <= 15; i++) {
      await assertSucceeds(addCounted(db(), `in-${i}`, "income"));
      await assertSucceeds(addCounted(db(), `ex-${i}`, "expense"));
    }
    await assertFails(addCounted(db(), "in-16", "income"));
    await assertFails(addCounted(db(), "ex-16", "expense"));
  });

  test("all 30 can be expenses", async () => {
    await seed(LIFETIME, {expense: 29, lastTxId: "x"});
    await assertSucceeds(addCounted(db(), "ex-30", "expense"));
    await assertFails(addCounted(db(), "ex-31", "expense"));
  });

  test("income and expense share the allowance", async () => {
    await seed(LIFETIME, {income: 20, expense: 10, lastTxId: "x"});
    await assertFails(addCounted(db(), "in-21", "income"));
    await assertFails(addCounted(db(), "ex-11", "expense"));
  });

  test("the free entries do not come back on a new day", async () => {
    // Nothing today, but 30 used on earlier days.
    await seed(LIFETIME, {income: 12, expense: 18, lastTxId: "x"});
    await assertFails(addCounted(db(), "in-1", "income"));
  });

  test("there is no daily limit within the 30", async () => {
    await seed(`users/${UID}/usage/${today()}`, {expense: 25, lastTxId: "x"});
    await seed(LIFETIME, {expense: 25, lastTxId: "x"});
    await assertSucceeds(addCounted(db(), "ex-26", "expense"));
  });
});

describe("paid plans", () => {
  async function allowsUpTo(planName, limit) {
    await seed(`users/${UID}`, plan(planName));
    // Far past the free 30: a paid plan only counts the day.
    await seed(LIFETIME, {income: 400, expense: 100, lastTxId: "x"});
    await seed(`users/${UID}/usage/${today()}`, {
      income: limit - 1 - 5, expense: 5, lastTxId: "x",
    });
    await assertSucceeds(addCounted(db(), "last", "income"));
    await assertFails(addCounted(db(), "over", "expense"));
  }

  test("Basic allows 50 a day", () => allowsUpTo("basic", 50));
  test("Standard allows 100 a day", () => allowsUpTo("standard", 100));
  test("Premium allows 60 a day", () => allowsUpTo("premium", 60));

  test("a cancelled plan keeps its limit until the paid month ends", async () => {
    await seed(`users/${UID}`, plan("premium", {status: "canceled"}));
    await seed(`users/${UID}/usage/${today()}`, {income: 20, lastTxId: "x"});
    await assertSucceeds(addCounted(db(), "in-21", "income"));
  });

  test("an expired plan falls back to the free limit", async () => {
    await seed(`users/${UID}`, plan("premium", {days: -1}));
    await seed(LIFETIME, {income: 30, lastTxId: "x"});
    await assertFails(addCounted(db(), "in-31", "income"));
  });

  test("a plan on hold falls back to the free limit", async () => {
    await seed(`users/${UID}`, plan("premium", {status: "on_hold"}));
    await seed(LIFETIME, {expense: 30, lastTxId: "x"});
    await assertFails(addCounted(db(), "ex-31", "expense"));
  });
});

describe("the counter cannot be skipped or gamed", () => {
  test("a new entry without its counter bump is refused", async () => {
    await assertFails(addCounted(db(), "in-1", "income", {bump: false}));
  });

  test("a new entry without its lifetime bump is refused", async () => {
    await assertFails(addCounted(db(), "in-1", "income", {lifetime: false}));
  });

  test("the lifetime counter cannot be lowered, reset or deleted", async () => {
    await seed(LIFETIME, {income: 30, lastTxId: "x"});
    await assertFails(setDoc(doc(db(), LIFETIME), {
      income: 0, lastTxId: "x", updatedAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(doc(db(), LIFETIME), {income: increment(-1)}));
    await assertFails(deleteDoc(doc(db(), LIFETIME)));
  });

  test("one bump cannot cover two new entries", async () => {
    const f = db();
    const batch = writeBatch(f);
    batch.set(doc(f, `users/${UID}/transactions/a`), entry("income"));
    batch.set(doc(f, `users/${UID}/transactions/b`), entry("income"));
    batch.set(doc(f, `users/${UID}/usage/${today()}`), {
      income: increment(1), lastTxId: "a", updatedAt: serverTimestamp(),
    }, {merge: true});
    await assertFails(batch.commit());
  });

  test("bumping the other type does not count", async () => {
    await assertFails(addCounted(db(), "in-1", "income", {bumpType: "expense"}));
  });

  test("bumping by two is refused", async () => {
    await assertFails(addCounted(db(), "in-1", "income", {by: 2}));
  });

  test("the bump must name the entry it is for", async () => {
    await assertFails(addCounted(db(), "in-1", "income", {lastTxId: "other"}));
  });

  test("the bump must be on the entry's own day", async () => {
    await assertFails(addCounted(db(), "in-1", "income", {day: "2001-01-01"}));
  });

  test("counters cannot be lowered, reset or deleted", async () => {
    const path = `users/${UID}/usage/${today()}`;
    await seed(path, {income: 14, lastTxId: "x"});
    await assertFails(setDoc(doc(db(), path), {
      income: 0, lastTxId: "x", updatedAt: serverTimestamp(),
    }));
    await assertFails(updateDoc(doc(db(), path), {income: increment(-1)}));
    await assertFails(deleteDoc(doc(db(), path)));
  });

  test("entries more than 3 days old are refused", async () => {
    const old = new Date(Date.now() - 4 * 864e5);
    await assertFails(addCounted(db(), "in-1", "income", {createdAt: old}));
  });

  test("entries made 2 days ago (offline) still upload", async () => {
    const recent = new Date(Date.now() - 2 * 864e5);
    await assertSucceeds(addCounted(db(), "in-1", "income", {createdAt: recent}));
  });

  test("entries dated in the future are refused", async () => {
    const later = new Date(Date.now() + 3 * 3600e3);
    await assertFails(addCounted(db(), "in-1", "income", {createdAt: later}));
  });

  test("a new entry without its timezone offset is refused", async () => {
    await assertFails(addCounted(db(), "in-1", "income", {
      override: {createdTzOffsetMinutes: null},
      day: today(),
    }));
  });

  test("an out-of-range timezone offset is refused", async () => {
    await assertFails(addCounted(db(), "in-1", "income", {offset: 2000}));
  });
});

describe("days are the user's local days", () => {
  test("8:30 pm UTC counts as the next day in India", async () => {
    const now = new Date();
    // The latest 20:30 UTC that is no more than a day ago.
    const t = new Date(Date.UTC(
      now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate(), 20, 30));
    if (t > now) t.setUTCDate(t.getUTCDate() - 1);
    const nextDay = usageDay(t, IST);
    await assertSucceeds(addCounted(db(), "in-1", "income", {
      createdAt: t, day: nextDay,
    }));
    await assertFails(addCounted(db(), "in-2", "income", {
      createdAt: t, day: t.toISOString().slice(0, 10),
    }));
  });
});

describe("existing entries", () => {
  test("editing an entry needs no counter bump", async () => {
    await seed(`users/${UID}/transactions/t1`, entry("expense"));
    await assertSucceeds(setDoc(
      doc(db(), `users/${UID}/transactions/t1`),
      {...entry("expense"), amount: 999},
      {merge: true},
    ));
  });

  test("replaying an upload that already landed is accepted", async () => {
    await assertSucceeds(addCounted(db(), "in-1", "income"));
    await assertSucceeds(addCounted(db(), "in-1", "income"));
  });
});

describe("plan fields are server-owned", () => {
  test("the app cannot give itself a plan when creating the profile", async () => {
    await env.clearFirestore();
    await assertFails(setDoc(doc(db(), `users/${UID}`), plan("premium")));
    await assertSucceeds(setDoc(doc(db(), `users/${UID}`), {email: "a@b.c"}));
  });

  test("the app cannot change its plan or expiry", async () => {
    await seed(`users/${UID}`, plan("basic"));
    await assertFails(updateDoc(doc(db(), `users/${UID}`), {
      subscriptionPlan: "premium",
    }));
    await assertFails(updateDoc(doc(db(), `users/${UID}`), {
      subscriptionExpiresAt: Timestamp.fromDate(new Date(Date.now() + 1e12)),
    }));
    await assertSucceeds(updateDoc(doc(db(), `users/${UID}`), {
      displayName: "Asha",
    }));
  });

  test("other users' counters are private", async () => {
    await seed(`users/${UID}/usage/${today()}`, {income: 1, lastTxId: "x"});
    const other = env.authenticatedContext("mallory").firestore();
    await assertFails(setDoc(doc(other, `users/${UID}/usage/${today()}`), {
      income: increment(1), lastTxId: "y", updatedAt: serverTimestamp(),
    }, {merge: true}));
  });
});

describe("accounts and transfers", () => {
  const account = (over = {}) => ({
    name: "SBI savings", kind: "bank", openingBalance: 12000,
    createdAt: Timestamp.now(), ...over,
  });
  const transfer = (over = {}) => ({
    fromAccountId: "sbi", toAccountId: "cash",
    fromAccountName: "SBI savings", toAccountName: "Cash in hand",
    amount: 2000, date: Timestamp.now(), note: "ATM",
    createdAt: Timestamp.now(), ...over,
  });

  test("an account, even overdrawn, can be added and renamed", async () => {
    const ref = doc(db(), `users/${UID}/accounts/sbi`);
    await assertSucceeds(setDoc(ref, account({openingBalance: -500})));
    await assertSucceeds(updateDoc(ref, {name: "SBI salary"}));
    await assertFails(updateDoc(ref, {createdAt: Timestamp.now()}));
  });

  test("account fields are checked, and no account numbers", async () => {
    const ref = doc(db(), `users/${UID}/accounts/a`);
    await assertFails(setDoc(ref, account({kind: "crypto"})));
    await assertFails(setDoc(ref, account({name: " "})));
    await assertFails(setDoc(ref, account({name: "SBI 123456789012"})));
    await assertFails(setDoc(ref, account({ifsc: "SBIN0001"})));
    await assertFails(setDoc(ref, account({openingBalance: "lots"})));
  });

  test("a transfer moves a positive amount between two accounts",
    async () => {
      const ref = doc(db(), `users/${UID}/transfers/x1`);
      await assertSucceeds(setDoc(ref, transfer()));
      await assertSucceeds(deleteDoc(ref));
      await assertFails(setDoc(ref, transfer({amount: 0})));
      await assertFails(setDoc(ref, transfer({toAccountId: "sbi"})));
      await assertFails(setDoc(ref, transfer({type: "income"})));
    });

  test("other users cannot see or add them", async () => {
    await seed(`users/${UID}/accounts/sbi`, account());
    const other = env.authenticatedContext("mallory").firestore();
    await assertFails(setDoc(
      doc(other, `users/${UID}/transfers/x`), transfer()));
    await assertFails(updateDoc(
      doc(other, `users/${UID}/accounts/sbi`), {openingBalance: 1e9}));
  });
});

describe("receipts", () => {
  const photo = (size) => ({
    image: Bytes.fromUint8Array(new Uint8Array(size)),
    contentType: "image/jpeg",
    createdAt: Timestamp.now(),
  });

  test("a photo up to 900 KB can be stored and removed", async () => {
    const ref = doc(db(), `users/${UID}/receipts/t1`);
    await assertSucceeds(setDoc(ref, photo(200 * 1024)));
    await assertSucceeds(deleteDoc(ref));
  });

  test("too large, not bytes or someone else's is refused", async () => {
    await assertFails(setDoc(doc(db(), `users/${UID}/receipts/t1`),
      photo(950 * 1024)));
    await assertFails(setDoc(doc(db(), `users/${UID}/receipts/t1`),
      {...photo(10), image: "data:image/jpeg;base64,AAAA"}));
    const other = env.authenticatedContext("mallory").firestore();
    await assertFails(setDoc(doc(other, `users/${UID}/receipts/t1`),
      photo(10)));
  });
});

describe("referrals are server-owned", () => {
  test("the app cannot write its own referral fields", async () => {
    for (const patch of [
      {referralCode: "ABCD2345"},
      {referredBy: "someone"},
      {referralRewards: 12},
      {referralCount: 99},
      {referralFailures: 0},
      {referralPaid: 7},
      {referralOwed: 1},
      {referralConverted: true},
      {referralFailureAt: Timestamp.now()},
    ]) {
      await assertFails(updateDoc(doc(db(), `users/${UID}`), patch));
    }
    await assertSucceeds(updateDoc(doc(db(), `users/${UID}`), {
      displayName: "Asha",
    }));
  });

  test("the code and referral records are closed to the app", async () => {
    await seed("referralCodes/ABCD2345", {uid: UID});
    await seed(`referrals/${UID}`, {referrer: "x"});
    await assertFails(getDoc(doc(db(), "referralCodes/ABCD2345")));
    await assertFails(setDoc(doc(db(), "referralCodes/ZZZZ2345"), {uid: UID}));
    await assertFails(getDoc(doc(db(), `referrals/${UID}`)));
    await assertFails(setDoc(doc(db(), `referrals/${UID}`), {referrer: "y"}));
  });

  test("a referral month lifts the free limit until it ends", async () => {
    const referral = (days) => ({
      ...plan("premium", {status: "canceled", days}),
      subscriptionPlatform: "referral",
    });
    await seed(LIFETIME, {income: 30, lastTxId: "x"});

    await seed(`users/${UID}`, referral(20));
    await assertSucceeds(addCounted(db(), "in-31", "income"));

    await seed(`users/${UID}`, referral(-1));
    await assertFails(addCounted(db(), "in-32", "income"));
  });
});

describe("in-app feedback", () => {
  const entry = (over = {}) => ({
    uid: UID,
    type: "bug",
    message: "The budget sheet cut off my text",
    appVersion: "1.0.0+13",
    platform: "android",
    createdAt: serverTimestamp(),
    ...over,
  });

  test("a signed-in user can send feedback, and not read it back", async () => {
    await assertSucceeds(setDoc(doc(db(), "feedback/f1"), entry()));
    await assertSucceeds(setDoc(doc(db(), "feedback/f2"),
      entry({email: "asha@example.com", type: "idea"})));
    await assertFails(getDoc(doc(db(), "feedback/f1")));
    await assertFails(updateDoc(doc(db(), "feedback/f1"), {message: "edited"}));
    await assertFails(deleteDoc(doc(db(), "feedback/f1")));
  });

  test("it must be the sender's own, well-formed and not oversized", async () => {
    const anon = env.unauthenticatedContext().firestore();
    await assertFails(setDoc(doc(anon, "feedback/f1"), entry()));
    await assertFails(setDoc(doc(db(), "feedback/f1"), entry({uid: "mallory"})));
    await assertFails(setDoc(doc(db(), "feedback/f1"), entry({type: "spam"})));
    await assertFails(setDoc(doc(db(), "feedback/f1"), entry({message: "hi"})));
    await assertFails(setDoc(doc(db(), "feedback/f1"),
      entry({message: "x".repeat(2001)})));
    await assertFails(setDoc(doc(db(), "feedback/f1"),
      entry({createdAt: Timestamp.fromDate(new Date("2020-01-01"))})));
    await assertFails(setDoc(doc(db(), "feedback/f1"), entry({admin: true})));
  });
});

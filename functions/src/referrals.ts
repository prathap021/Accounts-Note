/**
 * Referrals: a member earns a year of Premium when seven of the friends they
 * invited have each bought a plan, monthly or yearly. A friend joining earns
 * nothing on its own, and the friend gets nothing for entering a code, so
 * the reward follows real purchases and cannot be farmed with fake accounts.
 *
 * Everything that grants time happens here, with the admin SDK. The app can
 * neither write the plan fields nor the referral fields (firestore.rules).
 *
 * The grant is written as a non-renewing Premium ("canceled" with an expiry),
 * the same shape the app and rules already treat as "live until the date".
 * A real purchase replaces it (see linkAndApply in subscriptions.ts), and an
 * account that already pays is never touched: the year it earned is kept
 * (referralOwed) and given when its paid plan has ended.
 */
import * as functions from "firebase-functions/v1";
import {
  getFirestore,
  Timestamp,
  FieldValue,
} from "firebase-admin/firestore";
import {getAuth} from "firebase-admin/auth";
import {randomInt} from "crypto";
import {runAs} from "./runtime";

const DAY_MS = 24 * 60 * 60 * 1000;

/** Days of Premium one reward gives: a year. */
export const REFERRAL_DAYS = 365;

/** Invited friends who must have bought a plan to earn one reward. */
export const REFERRALS_PER_REWARD = 7;

/** Rewards one member can earn: three free years (21 paying friends). */
export const MAX_REWARDS = 3;

/**
 * A code is for new accounts: it must be redeemed within this many days of
 * signing up, so existing accounts cannot be turned into free months.
 */
export const MAX_ACCOUNT_AGE_DAYS = 14;

/** Wrong codes one account may try in a day before it is paused. */
export const MAX_MISSES = 10;

/** Letters and digits that cannot be misread (no 0/O, 1/I/L). */
const ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
const CODE_LENGTH = 8;

const db = () => getFirestore();

type AccountLookup = (uid: string) => Promise<Date | null>;

const authCreatedAt: AccountLookup = async (uid) => {
  const created = (await getAuth().getUser(uid)).metadata.creationTime;
  return created ? new Date(created) : null;
};

let accountCreatedAt: AccountLookup = authCreatedAt;

/**
 * Replaces how an account's sign-up date is found. For tests, which have no
 * Authentication emulator.
 * @param {AccountLookup | null} lookup The stand-in, or null to restore.
 */
export function setAccountLookup(lookup: AccountLookup | null): void {
  accountCreatedAt = lookup ?? authCreatedAt;
}

/**
 * Counts a wrong code against the account, outside any transaction (a
 * failed call rolls its own writes back).
 * @param {string} uid The account that tried.
 * @param {Date} now The moment.
 */
async function recordMiss(uid: string, now: Date): Promise<void> {
  const ref = db().collection("users").doc(uid);
  await db().runTransaction(async (t) => {
    const user = (await t.get(ref)).data() ?? {};
    const last =
      (user.referralFailureAt as Timestamp | undefined)?.toDate();
    const fresh = last && now.getTime() - last.getTime() < DAY_MS;
    t.set(ref, {
      referralFailures: (fresh ? (user.referralFailures ?? 0) : 0) + 1,
      referralFailureAt: Timestamp.fromDate(now),
    }, {merge: true});
  });
}

/**
 * Whether the account has used up today's wrong guesses.
 * @param {Record<string, unknown>} user The account's profile document.
 * @param {Date} now The moment.
 * @return {boolean} True while it is paused.
 */
export function isPaused(user: Record<string, unknown>, now: Date): boolean {
  const last = (user.referralFailureAt as Timestamp | undefined)?.toDate();
  return Boolean(last) && now.getTime() - last!.getTime() < DAY_MS &&
    ((user.referralFailures as number | undefined) ?? 0) >= MAX_MISSES;
}

/**
 * A fresh random code.
 * @return {string} Eight characters from the unambiguous alphabet.
 */
export function newCode(): string {
  let code = "";
  for (let i = 0; i < CODE_LENGTH; i++) {
    code += ALPHABET[randomInt(ALPHABET.length)];
  }
  return code;
}

/**
 * Tidies what a person typed or pasted into a code.
 * @param {unknown} raw What the app sent.
 * @return {string | null} The code, or null if it cannot be one.
 */
export function normalizeCode(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const code = raw.toUpperCase().replace(/[\s-]/g, "");
  if (code.length !== CODE_LENGTH) return null;
  for (const ch of code) if (!ALPHABET.includes(ch)) return null;
  return code;
}

/**
 * The profile fields that give [days] of Premium, or null when the account
 * already has a paid plan of its own that must not be disturbed.
 *
 * Time stacks on an earlier referral month that is still running.
 * @param {Record<string, unknown>} user The account's profile document.
 * @param {Date} now The moment of the grant.
 * @param {number} days How long to grant.
 * @return {Record<string, unknown> | null} Fields to merge, or null.
 */
export function referralGrant(
  user: Record<string, unknown>,
  now: Date,
  days = REFERRAL_DAYS
): Record<string, unknown> | null {
  const expiry =
    (user.subscriptionExpiresAt as Timestamp | null | undefined)?.toDate();
  const live =
    ["active", "grace", "canceled"].includes(
      user.subscriptionStatus as string) &&
    expiry !== undefined && expiry > now;
  if (live && user.subscriptionPlatform !== "referral") return null;

  const from = live && expiry ? expiry : now;
  const until = new Date(from.getTime() + days * 24 * 60 * 60 * 1000);
  return {
    subscriptionPlan: "premium",
    subscriptionStatus: "canceled",
    subscriptionExpiresAt: Timestamp.fromDate(until),
    subscriptionAutoRenewing: false,
    subscriptionPlatform: "referral",
    subscriptionProductId: "referral",
    subscriptionLinkId: FieldValue.delete(),
    subscriptionUpdatedAt: FieldValue.serverTimestamp(),
  };
}

/**
 * What changes on the referrer when one more invited friend has bought a
 * plan: the count of paying friends goes up, and every seventh earns a year.
 * @param {Record<string, unknown>} referrer The referrer's profile document.
 * @param {Date} now The moment.
 * @return {Record<string, unknown>} Fields to merge into the referrer.
 */
export function creditFields(
  referrer: Record<string, unknown>,
  now: Date
): Record<string, unknown> {
  const rewards = (referrer.referralRewards as number | undefined) ?? 0;
  const owed = (referrer.referralOwed as number | undefined) ?? 0;
  const paid = ((referrer.referralPaid as number | undefined) ?? 0) + 1;
  const earned = paid % REFERRALS_PER_REWARD === 0 &&
    rewards + owed < MAX_REWARDS;
  const grant = earned ? referralGrant(referrer, now) : null;
  return {
    ...(grant ?? {}),
    referralPaid: FieldValue.increment(1),
    ...(grant ? {referralRewards: FieldValue.increment(1)} : {}),
    // Earned while on a paid plan: kept, and given when it ends.
    ...(earned && !grant ? {referralOwed: FieldValue.increment(1)} : {}),
  };
}

/**
 * Whether the account holds a plan bought from a store that is running now.
 * @param {Record<string, unknown>} user The account's profile document.
 * @param {Date} now The moment.
 * @return {boolean} True for a live Google Play or App Store plan.
 */
export function hasBoughtPlan(
  user: Record<string, unknown>,
  now: Date
): boolean {
  const expiry =
    (user.subscriptionExpiresAt as Timestamp | null | undefined)?.toDate();
  return ["android", "ios"].includes(user.subscriptionPlatform as string) &&
    ["active", "grace", "canceled"].includes(
      user.subscriptionStatus as string) &&
    expiry !== undefined && expiry > now;
}

/**
 * Called after a store purchase is verified for [uid]. If that account was
 * invited with a code and this is its first purchase, it counts toward the
 * referrer's seven. Safe to call again: a friend is counted once.
 * @param {string} uid The account that bought.
 */
export async function creditReferrerForPurchase(uid: string): Promise<void> {
  const friendRef = db().collection("users").doc(uid);
  await db().runTransaction(async (t) => {
    const friend = (await t.get(friendRef)).data() ?? {};
    const referrerUid = friend.referredBy as string | undefined;
    if (!referrerUid || friend.referralConverted) return;
    const referrerRef = db().collection("users").doc(referrerUid);
    const referrerSnap = await t.get(referrerRef);
    t.set(friendRef, {referralConverted: true}, {merge: true});
    if (!referrerSnap.exists) return;
    t.set(referrerRef, creditFields(referrerSnap.data() ?? {}, new Date()),
      {merge: true});
  });
}

/**
 * Callable. The caller's own code, made on first use.
 */
export const getReferralCode = functions
  .runWith({
    ...runAs,
    invoker: "public",
    timeoutSeconds: 30,
    memory: "256MB",
  })
  .https.onCall(async (_data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError(
        "unauthenticated", "Sign in required.");
    }
    const uid = context.auth.uid;
    const userRef = db().collection("users").doc(uid);

    return db().runTransaction(async (t) => {
      const user = (await t.get(userRef)).data() ?? {};
      const owed = (user.referralOwed as number | undefined) ?? 0;
      let rewards = (user.referralRewards as number | undefined) ?? 0;
      const settle: Record<string, unknown> = {};

      // A month earned while a paid plan was running is given once it ends.
      if (owed > 0) {
        const grant = referralGrant(user, new Date(), owed * REFERRAL_DAYS);
        if (grant) {
          Object.assign(settle, grant, {
            referralOwed: 0,
            referralRewards: FieldValue.increment(owed),
          });
          rewards += owed;
        }
      }

      const summary = (code: string, pending: number) => ({
        code,
        rewards,
        referrals: user.referralCount ?? 0,
        paid: user.referralPaid ?? 0,
        perReward: REFERRALS_PER_REWARD,
        max: MAX_REWARDS,
        days: REFERRAL_DAYS,
        owed: pending,
        redeemed: Boolean(user.referredBy),
      });

      const existing = user.referralCode as string | undefined;
      if (existing) {
        if (Object.keys(settle).length > 0) {
          t.set(userRef, settle, {merge: true});
        }
        return summary(existing, Object.keys(settle).length > 0 ? 0 : owed);
      }
      let code = newCode();
      for (let i = 0; i < 5; i++) {
        const taken = await t.get(db().collection("referralCodes").doc(code));
        if (!taken.exists) break;
        code = newCode();
      }
      t.set(db().collection("referralCodes").doc(code), {
        uid,
        createdAt: FieldValue.serverTimestamp(),
      });
      t.set(userRef, {referralCode: code, ...settle}, {merge: true});
      return summary(code, owed);
    });
  });

/**
 * Callable. A friend claims a member's code: once per account, never one's
 * own, and never back to someone who was referred by the caller. The friend
 * gets nothing for it; it only links them to the member, who is rewarded
 * when seven such friends have bought a plan.
 */
export const redeemReferral = functions
  .runWith({
    ...runAs,
    invoker: "public",
    timeoutSeconds: 30,
    memory: "256MB",
  })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError(
        "unauthenticated", "Sign in required.");
    }
    if (context.auth.token.email_verified !== true) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Confirm your email address first, then enter the code.");
    }
    const friendUid = context.auth.uid;
    const now = new Date();

    const mine = (await db().collection("users").doc(friendUid).get()).data();
    if (mine && isPaused(mine, now)) {
      throw new functions.https.HttpsError(
        "resource-exhausted",
        "Too many wrong codes. Please try again tomorrow.");
    }
    const created = await accountCreatedAt(friendUid);
    if (!created ||
        now.getTime() - created.getTime() > MAX_ACCOUNT_AGE_DAYS * DAY_MS) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Referral codes are for new accounts, within " +
        `${MAX_ACCOUNT_AGE_DAYS} days of signing up.`);
    }
    const code = normalizeCode(data?.code);
    if (!code) {
      await recordMiss(friendUid, now);
      throw new functions.https.HttpsError(
        "invalid-argument", "That code does not look right. Check it and " +
        "try again.");
    }

    let missed = false;
    try {
      return await redeemOnce();
    } catch (e) {
      if (missed) await recordMiss(friendUid, now);
      throw e;
    }

    /**
     * The claim itself, in one transaction.
     * @return {Promise<object>} What the caller is told.
     */
    function redeemOnce() {
      return db().runTransaction(async (t) => {
        const codeSnap = await t.get(
          db().collection("referralCodes").doc(code as string));
        const referrerUid = codeSnap.data()?.uid as string | undefined;
        if (!referrerUid) {
          missed = true;
          throw new functions.https.HttpsError(
            "not-found", "No one has that code. Check it and try again.");
        }
        if (referrerUid === friendUid) {
          throw new functions.https.HttpsError(
            "failed-precondition", "That is your own code. Share it with a " +
          "friend instead.");
        }
        const friendRef = db().collection("users").doc(friendUid);
        const referrerRef = db().collection("users").doc(referrerUid);
        const [friendSnap, referrerSnap] = await Promise.all([
          t.get(friendRef), t.get(referrerRef)]);
        const friend = friendSnap.data() ?? {};
        const referrer = referrerSnap.data() ?? {};
        if (!referrerSnap.exists) {
        // The member closed their account; their code is dead.
          missed = true;
          throw new functions.https.HttpsError(
            "not-found", "No one has that code. Check it and try again.");
        }

        if (friend.referredBy) {
          throw new functions.https.HttpsError(
            "already-exists", "You have already used a referral code.");
        }
        if (referrer.referredBy === friendUid) {
          throw new functions.https.HttpsError(
            "failed-precondition",
            "You cannot use the code of someone you referred.");
        }


        // A friend who already bought a plan before entering the code counts
        // at once; otherwise they count when they buy.
        const boughtAlready = hasBoughtPlan(friend, now);

        t.set(friendRef, {
          referredBy: referrerUid,
          referredAt: FieldValue.serverTimestamp(),
          ...(boughtAlready ? {referralConverted: true} : {}),
        }, {merge: true});
        t.set(referrerRef, {
          referralCount: FieldValue.increment(1),
          ...(boughtAlready ? creditFields(referrer, now) : {}),
        }, {merge: true});
        t.set(db().collection("referrals").doc(friendUid), {
          referrer: referrerUid,
          code,
          converted: boughtAlready,
          createdAt: FieldValue.serverTimestamp(),
        });

        return {joined: true};
      });
    }
  });

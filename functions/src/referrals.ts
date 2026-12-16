/**
 * Referrals: a friend enters a member's code and both get a month of Premium.
 *
 * Everything that grants time happens here, with the admin SDK. The app can
 * neither write the plan fields nor the referral fields (firestore.rules), so
 * a code cannot be claimed twice, claimed on one's own account, or used to
 * grant more than the cap.
 *
 * The grant is written as a non-renewing Premium ("canceled" with an expiry),
 * the same shape the app and rules already treat as "live until the date".
 * A real purchase replaces it (see linkAndApply in subscriptions.ts), and an
 * account that already pays is never touched.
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

/** Days of Premium each side gets. */
export const REFERRAL_DAYS = 30;

/** Rewarded referrals one member can earn: a year of free months. */
export const MAX_REWARDS = 12;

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
      const existing = user.referralCode as string | undefined;
      if (existing) {
        return {
          code: existing,
          rewards: user.referralRewards ?? 0,
          referrals: user.referralCount ?? 0,
          max: MAX_REWARDS,
          days: REFERRAL_DAYS,
          redeemed: Boolean(user.referredBy),
        };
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
      t.set(userRef, {referralCode: code}, {merge: true});
      return {
        code,
        rewards: 0,
        referrals: 0,
        max: MAX_REWARDS,
        days: REFERRAL_DAYS,
        redeemed: Boolean(user.referredBy),
      };
    });
  });

/**
 * Callable. A friend claims a member's code: once per account, never one's
 * own, and never back to someone who was referred by the caller.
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
        const rewards = (referrer.referralRewards as number | undefined) ?? 0;
        if (rewards >= MAX_REWARDS) {
          throw new functions.https.HttpsError(
            "resource-exhausted", "This code has reached its limit.");
        }

        const friendGrant = referralGrant(friend, now);
        const referrerGrant = referralGrant(referrer, now);

        t.set(friendRef, {
          ...(friendGrant ?? {}),
          referredBy: referrerUid,
          referredAt: FieldValue.serverTimestamp(),
        }, {merge: true});
        t.set(referrerRef, {
          ...(referrerGrant ?? {}),
          referralCount: FieldValue.increment(1),
          ...(referrerGrant ? {referralRewards: FieldValue.increment(1)} : {}),
        }, {merge: true});
        t.set(db().collection("referrals").doc(friendUid), {
          referrer: referrerUid,
          code,
          friendRewarded: friendGrant !== null,
          referrerRewarded: referrerGrant !== null,
          createdAt: FieldValue.serverTimestamp(),
        });

        const grantedUntil =
        friendGrant?.subscriptionExpiresAt as Timestamp | undefined;
        const until = grantedUntil?.toDate();
        return {
          days: REFERRAL_DAYS,
          friendRewarded: friendGrant !== null,
          expiresAt: until?.toISOString() ?? null,
        };
      });
    }
  });

// Run with Node 24: node --test supabase/tests/google_play_acknowledgement.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import {
  acknowledgeVerifiedPurchase, interpretPlayPurchase,
} from "../functions/_shared/google_play_subscription.ts";

const pending = {
  acknowledgementState: "ACKNOWLEDGEMENT_STATE_PENDING",
  subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
  testPurchase: {},
  externalAccountIdentifiers: { obfuscatedExternalAccountId: "owner" },
  lineItems: [{
    productId: "grace_connect_tier_0_50",
    expiryTime: "2099-01-01T00:00:00Z",
    autoRenewingPlan: { autoRenewEnabled: true },
    offerDetails: { basePlanId: "monthly" },
  }],
};
const done = { ...pending, acknowledgementState: "ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED" };

async function check(posts, reads, delays, expected, initial = pending) {
  const actual = [];
  const result = await acknowledgeVerifiedPurchase(
    interpretPlayPurchase(initial, Date.now()), initial.acknowledgementState,
    async () => {
      assert.ok(posts.length);
      return new Response(null, { status: posts.shift() });
    },
    async () => {
      assert.ok(reads.length);
      const record = reads.shift();
      return typeof record === "number"
        ? new Response(null, { status: record }) : Response.json(record);
    },
    async ms => { actual.push(ms); },
  );
  assert.equal(result, expected);
  assert.deepEqual(actual, delays);
  assert.deepEqual(posts, []);
  assert.deepEqual(reads, []);
}

test("already confirmed", () => check([], [], [], true, done));
test("ordinary success", () => check([204], [], [], true));
test("concurrent restore won", () => check([409], [done], [250], true));
test("retry while pending", () => check([409, 204], [pending], [250], true));
test("final conflict resolved", () =>
  check([409, 409, 409], [pending, pending, done], [250, 500, 1000], true));
test("exhaustion fails closed", () =>
  check([409, 409, 409], [pending, pending, pending], [250, 500, 1000], false));
test("permission failure", () => check([403], [], [], false));
test("verification failed", () => check([409], [503], [250], false));
test("missing state", () => check([], [], [], false, { ...pending, acknowledgementState: undefined }));
test("changed account", () => check([409], [{ ...done, externalAccountIdentifiers: {} }], [250], false));
test("changed mode", () => check([409], [{ ...done, testPurchase: undefined }], [250], false));
test("expired during conflict", () => check([409], [{ ...done, subscriptionState: "SUBSCRIPTION_STATE_EXPIRED" }], [250], false));

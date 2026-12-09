import { deepStrictEqual as assertEquals } from "node:assert/strict";
import {
  interpretPlayPurchase,
  playProduct,
} from "./google_play_subscription.ts";

const now = Date.parse("2026-12-09T12:00:00Z");
const purchase = {
  startTime: "2026-12-01T12:00:00Z",
  subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
  acknowledgementState: "ACKNOWLEDGEMENT_STATE_PENDING",
  externalAccountIdentifiers: {
    obfuscatedExternalAccountId: "leader",
    obfuscatedExternalProfileId: "checkout",
  },
  lineItems: [{
    productId: "grace_connect_tier_0_50",
    expiryTime: "2027-01-01T12:00:00Z",
    latestSuccessfulOrderId: "order-1",
    autoRenewingPlan: { autoRenewEnabled: true },
    offerDetails: { basePlanId: "monthly" },
  }],
};

Deno.test("Play catalogue maps public tiers and excludes enterprise quotes", () => {
  assertEquals(playProduct("tier_0_50"), "grace_connect_tier_0_50");
  assertEquals(playProduct("tier_901_1000"), "grace_connect_tier_901_1000");
  assertEquals(playProduct("enterprise_1001_plus"), null);
});

Deno.test("Play lifecycle distinguishes paid, cancelled, held and pending", () => {
  const states = [
    ["ACTIVE", "active", true],
    ["CANCELED", "active", false],
    ["IN_GRACE_PERIOD", "grace_period", true],
    ["ON_HOLD", "past_due", true],
    ["PAUSED", "past_due", true],
    ["PENDING", "pending", false],
    ["EXPIRED", "cancelled", false],
  ] as const;
  for (const [google, expected, renews] of states) {
    const result = interpretPlayPurchase({
      ...purchase,
      subscriptionState: "SUBSCRIPTION_STATE_" + google,
    }, now);
    assertEquals(result?.state, expected);
    assertEquals(result?.autoRenews, renews);
  }
  assertEquals(
    interpretPlayPurchase(purchase, Date.parse("2027-02-01T12:00:00Z"))?.state,
    "inactive",
  );
});

Deno.test("Play verifies a monthly recurring line and preserves trusted checkout identifiers", () => {
  const result = interpretPlayPurchase({ ...purchase, testPurchase: {} }, now);
  assertEquals(result?.accountId, "leader");
  assertEquals(result?.checkoutId, "checkout");
  assertEquals(result?.order, "order-1");
  assertEquals(result?.test, true);
  assertEquals(result?.acknowledgementPending, true);
  assertEquals(
    interpretPlayPurchase({ ...purchase, lineItems: [] }, now),
    null,
  );
  assertEquals(
    interpretPlayPurchase({
      ...purchase,
      lineItems: [{
        ...purchase.lineItems[0],
        offerDetails: { basePlanId: "annual" },
      }],
    }, now),
    null,
  );
});

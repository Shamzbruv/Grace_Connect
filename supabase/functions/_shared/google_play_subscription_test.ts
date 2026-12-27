import { deepStrictEqual as assertEquals } from "node:assert/strict";
import {
  allowedPurchase,
  checkPlayDrafts,
  interpretPlayPurchase,
  playPlans,
  playProduct,
  playReadiness,
  testChurchId,
  validSelection,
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
        offerDetails: { basePlanId: "weekly" },
      }],
    }, now),
    null,
  );
});

Deno.test("All 25 allowed plans support an eligible one-month offer and base renewal", () => {
  const tiers = [
    "0_50",
    "51_100",
    "101_150",
    "151_200",
    "201_300",
    "301_400",
    "401_500",
    "501_700",
    "701_900",
    "901_1000",
  ];
  const products = tiers.map((range, index) => {
    const tier = "tier_" + range;
    const productId = "grace_connect_" + tier;
    const ids = index < 5
      ? ["monthly", "quarterly", "annual"]
      : ["monthly", "quarterly"];
    assertEquals(playPlans(tier), ids);
    assertEquals(validSelection(tier, "annual", "one-month-free"), index < 5);
    const basePlans = ids.map((basePlanId) => {
      for (const offerId of [undefined, "one-month-free", "other"]) {
        const line = {
          ...purchase.lineItems[0],
          productId,
          offerDetails: { basePlanId, offerId },
        };
        const parsed = interpretPlayPurchase(
          { ...purchase, lineItems: [line] },
          now,
        );
        assertEquals(
          parsed?.basePlanId,
          offerId === "other" ? undefined : basePlanId,
        );
        if (parsed) assertEquals(parsed.offerId, offerId ?? null);
      }
      return {
        basePlanId,
        state: "DRAFT",
        autoRenewingBasePlanType: {
          billingPeriodDuration: basePlanId === "monthly"
            ? "P1M"
            : basePlanId === "annual"
            ? "P1Y"
            : "P3M",
        },
      };
    });
    return { productId, basePlans };
  });
  const offers = products.flatMap((p) =>
    p.basePlans.map((b) => ({
      productId: p.productId,
      basePlanId: b.basePlanId,
      offerId: "one-month-free",
      state: "DRAFT",
      targeting: { acquisitionRule: {} },
      phases: [{
        duration: "P1M",
        recurrenceCount: 1,
        regionalConfigs: [{ free: {} }],
      }],
    }))
  );
  assertEquals(checkPlayDrafts(products, offers), { plans: 25, trials: 25 });
  const live = products.map((p) => ({
    ...p,
    basePlans: p.basePlans.map((b) => ({ ...b, state: "ACTIVE" })),
  }));
  const liveOffers = offers.map((o) => ({ ...o, state: "ACTIVE" }));
  assertEquals(
    playReadiness(live, liveOffers).rows.filter((r) => r.ready).length,
    25,
  );
  liveOffers[1].state = "INACTIVE";
  assertEquals(playReadiness(live, liveOffers).active, {
    plans: 25,
    trials: 24,
  });
  offers[1].phases[0].duration = "P1W";
  assertEquals(checkPlayDrafts(products, offers), { plans: 25, trials: 24 });
  assertEquals(playProduct("tier_1_99"), null);
  assertEquals(playPlans("enterprise_1001_plus"), []);
});
Deno.test("License purchases and live purchases cannot cross modes", () => {
  assertEquals(allowedPurchase("test", testChurchId, true), true);
  assertEquals(allowedPurchase("test", testChurchId, false), false);
  assertEquals(allowedPurchase("test", "other", true), false);
  assertEquals(allowedPurchase("test", undefined, true), false);
  assertEquals(allowedPurchase("production", testChurchId, true), false);
  assertEquals(allowedPurchase("production", undefined, false), true);
});

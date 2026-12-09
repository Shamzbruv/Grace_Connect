export const playPackage = "love.graceconnect";
export const playBasePlan = "monthly";

export function playProduct(tier: unknown): string | null {
  if (typeof tier !== "string" || !/^tier_\d{1,4}_\d{1,4}$/.test(tier)) {
    return null;
  }
  return "grace_connect_" + tier;
}

type PlayPurchase = {
  startTime?: string;
  subscriptionState?: string;
  acknowledgementState?: string;
  linkedPurchaseToken?: string;
  testPurchase?: Record<string, never>;
  externalAccountIdentifiers?: {
    obfuscatedExternalAccountId?: string;
    obfuscatedExternalProfileId?: string;
  };
  lineItems?: {
    productId?: string;
    expiryTime?: string;
    latestSuccessfulOrderId?: string;
    autoRenewingPlan?: { autoRenewEnabled?: boolean };
    offerDetails?: { basePlanId?: string };
  }[];
};

function date(value?: string): string | null {
  return value && Number.isFinite(Date.parse(value)) ? value : null;
}

export function interpretPlayPurchase(purchase: PlayPurchase, now: number) {
  // Grace Connect sells one auto-renewing monthly product per checkout.
  const item = purchase.lineItems?.[0];
  if (
    purchase.lineItems?.length !== 1 || !item?.productId ||
    !item.autoRenewingPlan || item.offerDetails?.basePlanId !== playBasePlan
  ) return null;

  const end = date(item.expiryTime);
  const googleState = purchase.subscriptionState;
  const hasPaidTime = end !== null && Date.parse(end) > now;
  let state: string;
  switch (googleState) {
    case "SUBSCRIPTION_STATE_PENDING":
      state = "pending";
      break;
    case "SUBSCRIPTION_STATE_ACTIVE":
    case "SUBSCRIPTION_STATE_CANCELED":
    case "SUBSCRIPTION_STATE_IN_GRACE_PERIOD":
      if (!end) return null;
      state = hasPaidTime
        ? googleState === "SUBSCRIPTION_STATE_IN_GRACE_PERIOD"
          ? "grace_period"
          : "active"
        : "inactive";
      break;
    case "SUBSCRIPTION_STATE_ON_HOLD":
    case "SUBSCRIPTION_STATE_PAUSED":
      state = "past_due";
      break;
    case "SUBSCRIPTION_STATE_EXPIRED":
    case "SUBSCRIPTION_STATE_PENDING_PURCHASE_CANCELED":
      state = "cancelled";
      break;
    default:
      return null;
  }

  return {
    state,
    googleState,
    product: item.productId,
    start: date(purchase.startTime),
    end,
    order: item.latestSuccessfulOrderId ?? null,
    autoRenews: (state === "active" || state === "grace_period" ||
      state === "past_due") &&
      item.autoRenewingPlan.autoRenewEnabled === true &&
      googleState !== "SUBSCRIPTION_STATE_CANCELED",
    acknowledgementPending:
      purchase.acknowledgementState === "ACKNOWLEDGEMENT_STATE_PENDING",
    test: purchase.testPurchase != null,
    linkedToken: purchase.linkedPurchaseToken ?? null,
    checkoutId:
      purchase.externalAccountIdentifiers?.obfuscatedExternalProfileId ?? null,
    accountId:
      purchase.externalAccountIdentifiers?.obfuscatedExternalAccountId ?? null,
  };
}

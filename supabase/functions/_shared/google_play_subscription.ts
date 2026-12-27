export const playPackage = "love.graceconnect";
export const testChurchId = "church_ebe10d6cacb74f7e8ca7f378f4b3b319";
export const trialOfferId = "one-month-free";
const tiers = [
  "tier_0_50",
  "tier_51_100",
  "tier_101_150",
  "tier_151_200",
  "tier_201_300",
  "tier_301_400",
  "tier_401_500",
  "tier_501_700",
  "tier_701_900",
  "tier_901_1000",
];

export function playProduct(tier: unknown): string | null {
  return typeof tier === "string" && tiers.includes(tier)
    ? "grace_connect_" + tier
    : null;
}

export function playPlans(tier: unknown): string[] {
  if (typeof tier !== "string" || !playProduct(tier)) return [];
  return tiers.indexOf(tier) < 5
    ? ["monthly", "quarterly", "annual"]
    : ["monthly", "quarterly"];
}

export function validSelection(tier: unknown, plan: unknown, offer: unknown) {
  return typeof plan === "string" && playPlans(tier).includes(plan) &&
    (offer === null || offer === trialOfferId);
}

export function allowedPurchase(
  mode: string,
  testChurch: string | undefined,
  testPurchase: boolean,
) {
  return mode === "test"
    ? testPurchase && testChurch === testChurchId
    : mode === "production" && !testPurchase;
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
    offerDetails?: { basePlanId?: string; offerId?: string };
  }[];
};

function date(value?: string): string | null {
  return value && Number.isFinite(Date.parse(value)) ? value : null;
}

export function interpretPlayPurchase(purchase: PlayPurchase, now: number) {
  // Only one recurring line may be bound to a checkout.
  const item = purchase.lineItems?.[0];
  const basePlanId = item?.offerDetails?.basePlanId;
  const offerId = item?.offerDetails?.offerId ?? null;
  const tier = item?.productId?.startsWith("grace_connect_")
    ? item.productId.slice("grace_connect_".length)
    : null;
  if (
    purchase.lineItems?.length !== 1 || !item?.productId ||
    !item.autoRenewingPlan || !basePlanId ||
    !validSelection(tier, basePlanId, offerId)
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
    basePlanId,
    offerId,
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

type SubscriptionDraft = {
  productId: string;
  basePlans: {
    basePlanId: string;
    state: string;
    regionalConfigs?: {
      regionCode: string;
      newSubscriberAvailability?: boolean;
      price?: { currencyCode: string; units?: string; nanos?: number };
    }[];
    autoRenewingBasePlanType?: { billingPeriodDuration: string };
  }[];
};
type OfferDraft = {
  productId: string;
  basePlanId: string;
  offerId: string;
  state: string;
  targeting?: { acquisitionRule?: unknown };
  phases: {
    duration: string;
    recurrenceCount: number;
    regionalConfigs: { regionCode?: string; free?: unknown }[];
  }[];
};

// Read-only diagnostics for authenticated RTDN test messages only.
export function checkPlayDrafts(
  products: SubscriptionDraft[],
  offers: OfferDraft[],
  expectedState = "DRAFT",
) {
  const periods = new Map([["monthly", "P1M"], ["quarterly", "P3M"], [
    "annual",
    "P1Y",
  ]]);
  let plans = 0, trials = 0;
  for (const tier of tiers) {
    const product = products.find((p) => p.productId === playProduct(tier));
    if (!product) continue;
    for (const id of playPlans(tier)) {
      const plan = product.basePlans.find((p) => p.basePlanId === id);
      if (
        plan?.state !== expectedState ||
        plan.autoRenewingBasePlanType?.billingPeriodDuration !== periods.get(id)
      ) continue;
      plans++;
      const offer = offers.find((o) =>
        o.productId === product.productId && o.basePlanId === id &&
        o.offerId === trialOfferId
      );
      const phase = offer?.phases?.[0];
      if (
        offer?.state === expectedState && offer.targeting?.acquisitionRule &&
        offer.phases.length === 1 && phase?.duration === "P1M" &&
        phase.recurrenceCount === 1 &&
        phase.regionalConfigs.length > 0 && phase.regionalConfigs.every((r) =>
          r.free != null
        )
      ) trials++;
    }
  }
  return { plans, trials };
}

/** Run only after the database accepts the checkout. Never replay the RPC. */
export async function acknowledgeVerifiedPurchase(
  original: NonNullable<ReturnType<typeof interpretPlayPurchase>>,
  state: unknown,
  post: () => Promise<Response>,
  read: () => Promise<Response>,
  wait: (ms: number) => Promise<void> = (ms) =>
    new Promise<void>((resolve) => setTimeout(resolve, ms)),
): Promise<boolean> {
  const done = "ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED";
  if (state === done) return true;
  if (!original.acknowledgementPending) return false;

  // A racing restore or notification can win the write. Check even the
  // final conflict, using the original token, before reporting success.
  for (const delay of [250, 500, 1000]) {
    const response = await post();
    if (response.ok) return true;
    if (response.status !== 409) return false;
    await wait(delay);
    const check = await read();
    if (!check.ok) return false;
    const raw: PlayPurchase = await check.json();
    const current = interpretPlayPurchase(raw, Date.now());
    if (
      !current || current.product !== original.product ||
      current.basePlanId !== original.basePlanId ||
      current.offerId !== original.offerId ||
      current.test !== original.test ||
      current.accountId !== original.accountId ||
      current.checkoutId !== original.checkoutId ||
      current.googleState !== original.googleState ||
      current.state !== original.state
    ) return false;
    if (raw.acknowledgementState === done) return true;
    if (!current.acknowledgementPending) return false;
  }
  return false;
}

// No customer, order, token or credential information in this operator-only read.
export function playReadiness(
  products: SubscriptionDraft[],
  offers: OfferDraft[],
) {
  const rows = tiers.flatMap((tier) =>
    playPlans(tier).map((id) => {
      const productId = playProduct(tier)!;
      const plan = products.find((p) => p.productId === productId)?.basePlans
        .find((p) => p.basePlanId === id);
      const trial = offers.find((o) =>
        o.productId === productId && o.basePlanId === id &&
        o.offerId === trialOfferId
      );
      const us = plan?.regionalConfigs?.find((c) => c.regionCode === "US")
        ?.price;
      const counts = plan && trial
        ? checkPlayDrafts([{ productId, basePlans: [plan] }], [trial], "ACTIVE")
        : null;
      return {
        productId,
        id,
        plan: plan?.state,
        trial: trial?.state,
        ready: counts?.trials === 1,
        us,
        jm: plan?.regionalConfigs?.find((c) => c.regionCode === "JM")?.price,
        jmTrial: trial?.phases?.[0]?.regionalConfigs?.some((c) =>
          c.regionCode === "JM" && c.free != null
        ),
        jamaica: plan?.regionalConfigs?.some((c) =>
          c.regionCode === "JM" && c.newSubscriberAvailability === true
        ),
      };
    })
  );
  return {
    rows,
    active: checkPlayDrafts(products, offers, "ACTIVE"),
    draft: checkPlayDrafts(products, offers),
  };
}

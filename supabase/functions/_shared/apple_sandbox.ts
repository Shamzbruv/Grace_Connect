// Apple has a separate product namespace. Use the same ten membership bounds.
export const appleTiers = [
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
export function appleProducts(tier: string) {
  const n = appleTiers.indexOf(tier);
  return n < 0
    ? []
    : (n < 5 ? ["monthly", "quarterly", "annual"] : ["monthly", "quarterly"])
      .map((period) => "love.graceconnect." + tier + "." + period);
}
export function sandboxState(
  status: number,
  expiry: number,
  revoked: number | undefined,
  grace: number | undefined,
  now = Date.now(),
) {
  if (!Number.isFinite(expiry) || !Number.isFinite(now)) {
    throw Error("Invalid dates");
  }
  if (revoked != null || status === 5) return "revoked";
  if (status === 4 && grace && grace > now) return "grace_period";
  if (status === 3) return "billing_retry";
  if (status === 2 || expiry <= now) return "expired";
  if (status === 1) return "active";
  throw Error("Unknown subscription status");
}
export function sameChain(
  a: {
    appAccountToken?: string;
    originalTransactionId?: string;
    productId?: string;
  },
  b: typeof a,
) {
  return !!a.appAccountToken && !!a.originalTransactionId && !!a.productId &&
    a.appAccountToken.toLowerCase() === b.appAccountToken?.toLowerCase() &&
    a.originalTransactionId === b.originalTransactionId &&
    a.productId === b.productId;
}

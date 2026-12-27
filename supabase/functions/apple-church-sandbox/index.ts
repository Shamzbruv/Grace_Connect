// Staged only. Neither this function nor its SQL can grant production access.
import { Buffer } from "node:buffer";
import {
  AppStoreServerAPIClient,
  Environment,
  SignedDataVerifier,
} from "npm:@apple/app-store-server-library@4.0.0";
import { authenticatedUser, serviceClient } from "../_shared/grace.ts";
import {
  appleProducts,
  appleTiers,
  sameChain,
  sandboxState,
} from "../_shared/apple_sandbox.ts";

const bundle = "love.graceconnect";
const reply = (
  status: number,
  data: unknown = { error: "Sandbox unavailable" },
) => Response.json(data, { status, headers: { "cache-control": "no-store" } });
function required(name: string) {
  const value = Deno.env.get(name)?.trim();
  if (!value) throw Error("Missing configuration");
  return value;
}
Deno.serve(async (request) => {
  if (request.method !== "POST") return reply(405);
  if (Deno.env.get("APPLE_BILLING_MODE") !== "sandbox") return reply(503);
  try {
    if (Number(request.headers.get("content-length")) > 65536) {
      return reply(413);
    }
    const raw = await request.text();
    if (raw.length > 65536) return reply(413);
    const body = JSON.parse(raw);
    const notification = typeof body?.signedPayload === "string";
    const church = required("APPLE_SANDBOX_CHURCH_ID");
    const client = serviceClient();
    let actor: string | null = null;
    if (!notification) {
      const user = await authenticatedUser(request).catch(() => null);
      if (!user || body.churchId !== church) return reply(403);
      actor = user.id;
      const { data, error } = await client.rpc(
        "get_web_subscription_portal_context_internal",
        { p_actor_id: actor },
      );
      if (error || data?.churchId !== church) return reply(403);
      if (body.action === "status") {
        const { data: access, error: failure } = await client.rpc(
          "apple_sandbox_access",
          { p_church: church, p_actor: actor },
        );
        return failure || !access
          ? reply(503)
          : reply(200, { sandbox: true, access });
      }
      if (body.action === "begin") {
        if (
          !appleProducts(data.calculatedTier?.tierCode).includes(body.product)
        ) return reply(400);
        const result = await client.rpc("begin_apple_sandbox", {
          p_church: church,
          p_actor: actor,
          p_product: body.product,
        });
        if (result.error || !result.data) return reply(409);
        return reply(200, { sandbox: true, token: result.data });
      }
      if (
        body.action !== "verify" || typeof body.signedTransaction !== "string"
      ) return reply(400);
    }

    // Trust comes from the pinned Apple roots and signed payloads, never a decoded client claim.
    const roots = required("APPLE_ROOT_CERTS_BASE64").split(",").map((v) =>
      Buffer.from(v.trim(), "base64")
    );
    const verifier = new SignedDataVerifier(
      roots,
      true,
      Environment.SANDBOX,
      bundle,
    );
    const event = notification
      ? await verifier.verifyAndDecodeNotification(body.signedPayload)
      : null;
    if (notification && event?.notificationType === "TEST") {
      return reply(200, { sandbox: true });
    }
    if (
      notification &&
      (!event?.notificationUUID || !event.notificationType ||
        event.data?.bundleId !== bundle ||
        event.data.environment !== Environment.SANDBOX)
    ) return reply(400);
    const signed = notification
      ? event?.data?.signedTransactionInfo
      : body.signedTransaction;
    if (!signed) return reply(400);
    const initial = await verifier.verifyAndDecodeTransaction(signed);
    if (
      !initial.originalTransactionId || !initial.appAccountToken ||
      !initial.transactionId ||
      !appleTiers.flatMap(appleProducts).includes(initial.productId ?? "")
    ) return reply(403);
    const api = new AppStoreServerAPIClient(
      required("APPLE_IAP_SIGNING_KEY").replaceAll("\\n", "\n"),
      required("APPLE_IAP_KEY_ID"),
      required("APPLE_ISSUER_ID"),
      bundle,
      Environment.SANDBOX,
    );
    const statuses = await api.getAllSubscriptionStatuses(
      initial.originalTransactionId,
    );
    const item = statuses.data?.flatMap((g) => g.lastTransactions ?? []).find(
      (t) => t.originalTransactionId === initial.originalTransactionId,
    );
    if (
      !item?.signedTransactionInfo || !item.signedRenewalInfo ||
      item.status == null
    ) return reply(503);
    const current = await verifier.verifyAndDecodeTransaction(
      item.signedTransactionInfo,
    );
    const renewal = await verifier.verifyAndDecodeRenewalInfo(
      item.signedRenewalInfo,
    );
    if (
      !sameChain(initial, current) || !current.signedDate ||
      !current.expiresDate || !current.transactionId ||
      current.inAppOwnershipType !== "PURCHASED" ||
      current.type !== "Auto-Renewable Subscription" ||
      renewal.originalTransactionId !== current.originalTransactionId ||
      (renewal.productId != null && renewal.productId !== current.productId) ||
      !renewal.signedDate
    ) return reply(409);
    const state = sandboxState(
      item.status,
      current.expiresDate,
      current.revocationDate,
      renewal.gracePeriodExpiresDate,
    );
    const result = await client.rpc("apply_apple_sandbox", {
      p_church: church,
      p_actor: actor,
      p_token: current.appAccountToken,
      p_product: current.productId,
      p_original: current.originalTransactionId,
      p_transaction: current.transactionId,
      p_signed: Math.max(current.signedDate, renewal.signedDate),
      p_state: state,
      p_event: event?.notificationUUID ?? null,
      p_kind: event?.notificationType ?? null,
      p_end: new Date(
        state === "grace_period"
          ? renewal.gracePeriodExpiresDate!
          : current.expiresDate,
      ).toISOString(),
      p_renews: renewal.autoRenewStatus === 1,
    });
    if (result.error) return reply(503);
    if (!result.data) return reply(409);
    return reply(200, {
      sandbox: true,
      transactionId: initial.transactionId,
      state: result.data,
    });
  } catch {
    // Never log a JWS, purchase identifiers or a service credential.
    return reply(503);
  }
});

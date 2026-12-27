import {
  createRemoteJWKSet,
  importPKCS8,
  jwtVerify,
  SignJWT,
} from "npm:jose@6.1.0";
import {
  accessTokenFromRequest,
  anonClient,
  authenticatedUser,
  handleOptions,
  jsonResponse,
  serviceClient,
} from "../_shared/grace.ts";
import {
  acknowledgeVerifiedPurchase,
  allowedPurchase,
  checkPlayDrafts,
  interpretPlayPurchase,
  playPackage,
  playPlans,
  playProduct,
  playReadiness,
  testChurchId,
  validSelection,
} from "../_shared/google_play_subscription.ts";

const tokenUrl = "https://oauth2.googleapis.com/token";
const googleKeys = createRemoteJWKSet(
  new URL("https://www.googleapis.com/oauth2/v3/certs"),
);
const publisherUrl =
  "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/" +
  playPackage + "/purchases";
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
let cachedToken: { value: string; expiresAt: number } | null = null;

class BillingError extends Error {
  constructor(message: string, readonly status: number) {
    super(message);
  }
}

function config() {
  const mode = Deno.env.get("PLAY_BILLING_MODE");
  const credentials = Deno.env.get("PLAY_PUBLISHER_SERVICE_ACCOUNT");
  const audience = Deno.env.get("PLAY_PUBSUB_AUDIENCE");
  const subscriber = Deno.env.get("PLAY_PUBSUB_PUSH_ACCOUNT");
  const subscription = Deno.env.get("PLAY_PUBSUB_SUBSCRIPTION");
  const testChurch = Deno.env.get("PLAY_BILLING_TEST_CHURCH_ID");
  if (
    (mode !== "test" && mode !== "production") || !credentials || !audience ||
    !subscriber || !subscription ||
    (mode === "test" && testChurch !== testChurchId)
  ) return null;
  const { client_email, private_key } = JSON.parse(credentials);
  if (typeof client_email !== "string" || typeof private_key !== "string") {
    return null;
  }
  return {
    mode,
    client_email,
    private_key,
    audience,
    subscriber,
    subscription,
    testChurch,
  };
}

type Config = NonNullable<ReturnType<typeof config>>;

async function sha256(value: string) {
  const hash = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return Array.from(
    new Uint8Array(hash),
    (part) => part.toString(16).padStart(2, "0"),
  ).join("");
}

async function publisherToken(settings: Config): Promise<string> {
  if (cachedToken && cachedToken.expiresAt > Date.now() + 60_000) {
    return cachedToken.value;
  }
  const key = await importPKCS8(settings.private_key, "RS256");
  const assertion = await new SignJWT({
    scope: "https://www.googleapis.com/auth/androidpublisher",
  })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" }).setIssuer(
      settings.client_email,
    )
    .setAudience(tokenUrl).setIssuedAt().setExpirationTime("10m").sign(key);
  const response = await fetch(tokenUrl, {
    method: "POST",
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
    signal: AbortSignal.timeout(10_000),
  });
  if (!response.ok) {
    throw new BillingError(
      "Google Play verification is temporarily unavailable.",
      503,
    );
  }
  const token = await response.json();
  if (typeof token.access_token !== "string") {
    throw new BillingError(
      "Google Play verification is temporarily unavailable.",
      503,
    );
  }
  cachedToken = {
    value: token.access_token,
    expiresAt: Date.now() + Number(token.expires_in) * 1000,
  };
  return cachedToken.value;
}

function usableToken(value: unknown): value is string {
  return typeof value === "string" && value.length > 8 && value.length <= 4096;
}

async function reconcile(
  settings: Config,
  token: string,
  actor: string | null,
) {
  const headers = { Authorization: "Bearer " + await publisherToken(settings) };
  const observedAt = new Date();
  const lookupUrl = publisherUrl + "/subscriptionsv2/tokens/" +
    encodeURIComponent(token);
  const lookup = await fetch(
    lookupUrl,
    {
      headers,
      signal: AbortSignal.timeout(10_000),
    },
  );
  if (lookup.status === 404 || lookup.status === 410) {
    if (actor) {
      throw new BillingError("Google Play could not find that purchase.", 404);
    }
    return;
  }
  if (!lookup.ok) {
    throw new BillingError(
      "Google Play verification is temporarily unavailable.",
      503,
    );
  }

  const snapshot = await lookup.json();
  const purchase = interpretPlayPurchase(
    snapshot,
    observedAt.getTime(),
  );
  if (
    !purchase ||
    !allowedPurchase(settings.mode, settings.testChurch, purchase.test)
  ) {
    if (actor) {
      throw new BillingError(
        "This Google Play purchase is outside the available billing setup.",
        409,
      );
    }
    return;
  }

  const checkoutId = purchase.checkoutId && uuid.test(purchase.checkoutId)
    ? purchase.checkoutId
    : null;
  const common = {
    p_checkout_id: checkoutId,
    p_account_id: purchase.accountId,
    p_actor_id: actor,
    p_token_hash: await sha256(token),
    p_product_id: purchase.product,
    p_google_state: purchase.googleState,
    p_access_state: purchase.state,
    p_auto_renews: purchase.autoRenews,
    p_end: purchase.end,
    p_observed_at: observedAt.toISOString(),
  };
  const client = serviceClient();
  // Test events, including renewals and expiry, never call the entitlement RPC.
  const { data, error } = settings.mode === "test"
    ? await client.rpc("apply_google_play_test_internal", {
      ...common,
      p_test_church_id: settings.testChurch,
      p_is_test: purchase.test,
      p_base_plan: purchase.basePlanId,
      p_offer_id: purchase.offerId,
    })
    : await client.rpc("settle_play_plan", {
      ...common,
      p_linked_token_hash: purchase.linkedToken
        ? await sha256(purchase.linkedToken)
        : null,
      p_start: purchase.start,
      p_successful_order_id: purchase.order,
      p_base_plan: purchase.basePlanId,
      p_offer_id: purchase.offerId,
      p_is_test: purchase.test,
    });
  if (error) {
    throw new BillingError(
      "Could not save the verified Google Play purchase. Please try again.",
      503,
    );
  }
  if (data?.accepted !== true) {
    if (actor) {
      throw new BillingError(
        "This Google Play purchase could not be matched to a checkout on this account.",
        409,
      );
    }
    return;
  }

  if (["active", "grace_period"].includes(purchase.state)) {
    const confirmed = await acknowledgeVerifiedPurchase(
      purchase,
      snapshot.acknowledgementState,
      () =>
        fetch(
          publisherUrl + "/subscriptions/" +
            encodeURIComponent(purchase.product) +
            "/tokens/" + encodeURIComponent(token) + ":acknowledge",
          {
            method: "POST",
            headers: { ...headers, "Content-Type": "application/json" },
            body: "{}",
            signal: AbortSignal.timeout(10_000),
          },
        ),
      () => fetch(lookupUrl, { headers, signal: AbortSignal.timeout(10_000) }),
    );
    if (!confirmed) {
      throw new BillingError(
        "Google Play is still confirming the purchase. Please try Restore purchases.",
        503,
      );
    }
  }
  return data.state;
}

async function receiveNotification(
  request: Request,
  settings: Config,
  body: Record<string, unknown>,
) {
  const token = accessTokenFromRequest(request);
  if (!token) {
    throw new BillingError("A verified Google notification is required.", 401);
  }
  let claims;
  try {
    ({ payload: claims } = await jwtVerify(token, googleKeys, {
      issuer: ["https://accounts.google.com", "accounts.google.com"],
      audience: settings.audience,
      algorithms: ["RS256"],
      requiredClaims: ["exp", "iat", "sub", "email"],
    }));
  } catch {
    throw new BillingError("Google notification authentication failed.", 401);
  }
  if (
    claims.email !== settings.subscriber || claims.email_verified !== true ||
    body.subscription !== settings.subscription
  ) {
    throw new BillingError("Unexpected Google notification sender.", 403);
  }

  const encoded = (body.message as { data?: string } | undefined)?.data;
  if (!encoded) {
    throw new BillingError("A Google notification message is required.", 400);
  }
  let notification;
  try {
    const bytes = Uint8Array.from(atob(encoded), (c) => c.charCodeAt(0));
    notification = JSON.parse(new TextDecoder().decode(bytes));
  } catch {
    throw new BillingError("Invalid Google notification.", 400);
  }
  if (notification?.packageName !== playPackage) return;
  if (notification.testNotification && !notification.subscriptionNotification) {
    console.info("Verified Google Play RTDN test notification");
    if (settings.mode === "test") {
      // No token lookup, purchase acknowledgement or entitlement write.
      try {
        const { products, offers } = await loadCatalog(settings);
        const audit = checkPlayDrafts(
          products.subscriptions ?? [],
          offers.subscriptionOffers ?? [],
        );
        console.info("Play test catalog check", JSON.stringify(audit));
      } catch {
        console.error("Play test catalog check failed");
      }
    }
    return;
  }
  const purchaseToken = notification.subscriptionNotification?.purchaseToken;
  if (usableToken(purchaseToken)) {
    await reconcile(settings, purchaseToken, null);
  }
}

async function loadCatalog(settings: Config) {
  const headers = {
    Authorization: "Bearer " + await publisherToken(settings),
  };
  const url =
    "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/" +
    playPackage + "/subscriptions";
  const [products, offers] = await Promise.all(
    ["", "/-/basePlans/-/offers"].map(async (suffix) => {
      const response = await fetch(url + suffix + "?pageSize=100", {
        headers,
        signal: AbortSignal.timeout(12000),
      });
      if (!response.ok) throw new Error("Play catalog read failed");
      return response.json();
    }),
  );

  if (products.nextPageToken || offers.nextPageToken) {
    throw Error("Incomplete catalog");
  }
  return { products, offers };
}
Deno.serve(async (request) => {
  const options = handleOptions(request);
  if (options) return options;
  if (request.method !== "POST") {
    return jsonResponse({ error: "POST required." }, 405);
  }
  try {
    const bodyText = await request.text();
    if (bodyText.length > 16_384) {
      throw new BillingError("Request is too large.", 413);
    }
    let body: Record<string, unknown>;
    try {
      body = JSON.parse(bodyText);
      if (!body || typeof body !== "object" || Array.isArray(body)) {
        throw new Error();
      }
    } catch {
      throw new BillingError("A JSON object is required.", 400);
    }
    const settings = config();
    if (body.action === "operator_catalog" && settings) {
      const token = accessTokenFromRequest(request);
      if (!token) return jsonResponse({ error: "Forbidden" }, 403);
      // Verify the presented token with the project's gateway, never with a privileged fallback.
      const check = await anonClient(token).rpc("play_catalog_operator");
      if (check.error || check.data !== true) {
        return jsonResponse({ error: "Forbidden" }, 403);
      }
      const { products, offers } = await loadCatalog(settings);
      return Response.json({
        mode: settings.mode,
        ...playReadiness(
          products.subscriptions ?? [],
          offers.subscriptionOffers ?? [],
        ),
      }, { headers: { "cache-control": "no-store" } });
    }
    if (body.message) {
      if (!settings) {
        throw new BillingError("Google Play billing is unavailable.", 503);
      }
      await receiveNotification(request, settings, body);
      return jsonResponse({ ok: true });
    }
    const user = await authenticatedUser(request).catch(() => {
      throw new BillingError("Sign in to your Grace Connect account.", 401);
    });
    if (body.action === "verify") {
      if (!settings) {
        throw new BillingError("Google Play billing is unavailable.", 503);
      }
      if (!usableToken(body.purchaseToken)) {
        throw new BillingError(
          "A Google Play purchase token is required.",
          400,
        );
      }
      const state = await reconcile(settings, body.purchaseToken, user.id);
      return jsonResponse({
        ok: true,
        state,
        testMode: settings.mode === "test",
      });
    }
    if (body.action !== "catalog" && body.action !== "begin") {
      throw new BillingError("Unknown billing action.", 400);
    }
    if (!settings && body.action === "catalog") {
      return jsonResponse({ productId: null });
    }
    if (!settings) {
      throw new BillingError("Google Play billing is unavailable.", 503);
    }

    const client = serviceClient();
    const { data: church, error } = await client.rpc(
      "get_web_subscription_portal_context_internal",
      { p_actor_id: user.id },
    );
    if (
      error || church?.churchId !== body.churchId ||
      (settings.mode === "test" && church.churchId !== settings.testChurch)
    ) {
      if (body.action === "catalog") return jsonResponse({ productId: null });
      throw new BillingError(
        "This church does not have access to Google Play checkout.",
        403,
      );
    }
    const tier = church.calculatedTier?.tierCode;
    const productId = playProduct(tier);
    const testMode = settings.mode === "test";
    const trialBypass = testMode && church.churchId === testChurchId &&
      church.subscription?.status === "trialing" &&
      !church.subscription?.autoRenews &&
      church.subscription?.provider !== "google_play";
    if (body.action === "catalog") {
      return jsonResponse({
        productId,
        testMode,
        trialBypass,
        basePlanIds: playPlans(tier),
        // Preserve the existing production client's monthly contract.
        ...(testMode ? {} : { basePlanId: "monthly" }),
      });
    }
    const legacy = !testMode && body.basePlanId === undefined &&
      body.testMode === undefined;
    const plan = legacy ? "monthly" : body.basePlanId;
    const offer = body.offerId ?? null;
    if (
      !productId || body.productId !== productId ||
      (!legacy && body.testMode !== testMode) ||
      !validSelection(tier, plan, offer)
    ) {
      throw new BillingError(
        "Your church plan changed. Refresh the page and try again.",
        409,
      );
    }
    const accountId = await sha256("grace-connect-play:" + user.id);
    const args = {
      p_actor_id: user.id,
      p_church_id: church.churchId,
      p_tier_code: tier,
      p_account_id: accountId,
    };
    const { data: checkout, error: startError } = testMode
      ? await client.rpc("start_google_play_test_internal", {
        ...args,
        p_base_plan: plan,
        p_offer_id: offer,
      })
      : await client.rpc("begin_play_plan", {
        ...args,
        p_base_plan: plan,
        p_offer_id: offer,
      });
    if (startError) {
      const status = startError.code === "54000" ? 429 : 409;
      const message = startError.code === "23514" || status === 429
        ? startError.message
        : "Could not start checkout. Refresh your church subscription and try again.";
      throw new BillingError(message, status);
    }
    return jsonResponse({
      accountId,
      checkoutId: checkout.sessionId,
      testMode,
      basePlanId: plan,
      offerId: offer,
    });
  } catch (error) {
    if (error instanceof BillingError) {
      return jsonResponse({ error: error.message }, error.status);
    }
    console.error(
      "Google Play billing request failed",
      error instanceof Error ? error.name : "UnknownError",
    );
    return jsonResponse({
      error: "Google Play billing is temporarily unavailable.",
    }, 503);
  }
});

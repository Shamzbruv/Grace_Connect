import { jsonResponse, requireCronSecret, serviceClient } from "../_shared/grace.ts";

type BillingNotice = {
  notice_key: string;
  kind: "onboarding" | "payment" | "renewal";
  church_id: string;
  church_alias: string | null;
  church_name: string;
  payer_id: string | null;
  owner_id: string | null;
  paid_through: string | null;
};

const siteUrl = "https://graceconnect.love";

function noticeMessage(notice: BillingNotice): { subject: string; text: string } {
  if (notice.kind === "onboarding") {
    return {
      subject: "Your church is ready to set up Grace Connect billing",
      text: `${notice.church_name} is approved. Sign in to view your church’s plan and pay for access with Fygaro. Each payment covers one month.\n\n${siteUrl}/subscribe.html`,
    };
  }

  const paidThrough = new Intl.DateTimeFormat("en-JM", {
    dateStyle: "long",
    timeZone: "America/Jamaica",
  }).format(new Date(notice.paid_through!));
  if (notice.kind === "payment") {
    return {
      subject: "Grace Connect payment confirmed",
      text: `We verified your Fygaro payment for ${notice.church_name}. Your church’s workspace is paid through ${paidThrough}. View your subscription and billing history here:\n\n${siteUrl}/manage-subscription.html`,
    };
  }
  return {
    subject: "Your Grace Connect renewal is coming up",
    text: `${notice.church_name} is paid through ${paidThrough}. Sign in to pay for another month through Fygaro and keep your church workspace active.\n\n${siteUrl}/subscribe.html`,
  };
}

async function findRecipient(client: ReturnType<typeof serviceClient>, notice: BillingNotice): Promise<string | null> {
  const candidates = new Set([notice.payer_id, notice.owner_id]);
  for (const id of candidates) {
    if (!id) continue;
    const { data: churchId, error } = await client.rpc("web_subscription_leader_church_id", { p_actor_id: id });
    if (error || typeof churchId !== "string" || (churchId !== notice.church_id && churchId !== notice.church_alias)) continue;
    const { data } = await client.auth.admin.getUserById(id);
    if (data?.user?.email_confirmed_at && data.user.email) return data.user.email;
  }
  return null;
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return jsonResponse({ error: "POST required." }, 405);
  const forbidden = requireCronSecret(request, "DAILY_QUIZ_CRON_SECRET");
  if (forbidden) return forbidden;

  const apiKey = Deno.env.get("RESEND_API_KEY");
  const fromEmail = Deno.env.get("RESEND_FROM_EMAIL");
  if (!apiKey || !fromEmail) return jsonResponse({ error: "Billing email is not configured." }, 503);

  const client = serviceClient();
  const { data, error } = await client.rpc("church_billing_notice_candidates");
  if (error) return jsonResponse({ error: "Could not load billing notices." }, 500);

  let sent = 0;
  let failed = 0;
  for (const notice of (data ?? []) as BillingNotice[]) {
    try {
      const to = await findRecipient(client, notice);
      if (!to) continue;
      const { data: claimed, error: claimError } = await client.rpc("claim_church_billing_notice", { p_notice_key: notice.notice_key });
      if (claimError) throw claimError;
      if (!claimed) continue;

      const message = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${apiKey}`,
          "Content-Type": "application/json",
          "Idempotency-Key": `grace-billing/${notice.notice_key}`,
        },
        body: JSON.stringify({
          from: `${Deno.env.get("RESEND_FROM_NAME") ?? "Grace Connect"} <${fromEmail}>`,
          to: [to],
          reply_to: Deno.env.get("RESEND_REPLY_TO") ?? fromEmail,
          ...noticeMessage(notice),
        }),
        signal: AbortSignal.timeout(8000),
      });
      if (!message.ok) throw new Error("Billing email delivery failed.");
      const { error: markError } = await client.from("church_billing_notice_deliveries")
        .update({ sent_at: new Date().toISOString() }).eq("notice_key", notice.notice_key);
      if (markError) throw markError;
      sent += 1;
    } catch (_) {
      failed += 1;
    }
  }
  return jsonResponse({ ok: failed === 0, sent, failed }, failed ? 500 : 200);
});

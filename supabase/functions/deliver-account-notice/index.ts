import {
  createClient,
  SupabaseClient,
} from "https://esm.sh/@supabase/supabase-js@2.45.4";

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-cron-secret",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

export function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

export function handleOptions(request: Request): Response | null {
  return request.method === "OPTIONS"
    ? new Response("ok", { headers: corsHeaders })
    : null;
}

export function serviceClient(): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) throw new Error("Server configuration is incomplete.");
  return createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

export function anonClient(accessToken?: string): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !key) throw new Error("Server configuration is incomplete.");
  return createClient(url, key, {
    global: accessToken
      ? { headers: { Authorization: `Bearer ${accessToken}` } }
      : undefined,
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

function base64Url(input: ArrayBuffer | Uint8Array | string): string {
  const bytes = typeof input === "string"
    ? new TextEncoder().encode(input)
    : input instanceof ArrayBuffer
    ? new Uint8Array(input)
    : input;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(
    /=+$/,
    "",
  );
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const base64 = pem
    .replace("-----BEGIN PRIVATE KEY-----", "")
    .replace("-----END PRIVATE KEY-----", "")
    .replace(/\s+/g, "");
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}

async function googleAccessToken(
  serviceAccount: Record<string, string>,
): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = base64Url(JSON.stringify({
    iss: serviceAccount.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const signingInput = `${header}.${claim}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(serviceAccount.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(signingInput),
  );
  const jwt = `${signingInput}.${base64Url(signature)}`;
  const tokenResponse = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!tokenResponse.ok) throw new Error("Unable to authorize push delivery.");
  const tokenPayload = await tokenResponse.json();
  return String(tokenPayload.access_token ?? "");
}

export function notificationSoundProfile(
  type: string,
): { channelId: string; sound: string } {
  const normalized = String(type || "general").toLowerCase().replace(
    /[^a-z0-9_]+/g,
    "_",
  );
  const profiles: Record<string, { channelId: string; sound: string }> = {
    general: {
      channelId: "grace_default_channel_v1",
      sound: "grace_default.wav",
    },
    announcement: {
      channelId: "grace_default_channel_v1",
      sound: "grace_default.wav",
    },
    daily_motivation: {
      channelId: "grace_daily_word_channel_v1",
      sound: "grace_daily.wav",
    },
    daily_devotional: {
      channelId: "grace_daily_word_channel_v1",
      sound: "grace_daily.wav",
    },
    daily_bible_quiz: {
      channelId: "grace_daily_quiz_channel_v1",
      sound: "grace_quiz.wav",
    },
    quiz: { channelId: "grace_daily_quiz_channel_v1", sound: "grace_quiz.wav" },
    monthly_quiz_winners: {
      channelId: "grace_daily_quiz_channel_v1",
      sound: "grace_quiz.wav",
    },
    prayer: { channelId: "grace_prayer_channel_v1", sound: "grace_prayer.wav" },
    prayer_request: {
      channelId: "grace_prayer_channel_v1",
      sound: "grace_prayer.wav",
    },
    message: {
      channelId: "grace_messages_channel_v1",
      sound: "grace_message.wav",
    },
    direct_message: {
      channelId: "grace_messages_channel_v1",
      sound: "grace_message.wav",
    },
    message_request_received: {
      channelId: "grace_messages_channel_v1",
      sound: "grace_message.wav",
    },
    message_request_accepted: {
      channelId: "grace_messages_channel_v1",
      sound: "grace_message.wav",
    },
    message_request_denied: {
      channelId: "grace_messages_channel_v1",
      sound: "grace_message.wav",
    },
    live_stream: {
      channelId: "grace_live_channel_v1",
      sound: "grace_live.wav",
    },
    bible_streak_reminder: {
      channelId: "grace_daily_word_channel_v1",
      sound: "grace_daily.wav",
    },
    grace_room_invitation: {
      channelId: "grace_default_channel_v1",
      sound: "grace_default.wav",
    },
    event_rsvp_reminder: {
      channelId: "grace_default_channel_v1",
      sound: "grace_default.wav",
    },
  };
  return profiles[normalized] ?? profiles.general;
}

function notificationTag(params: {
  type: string;
  route: string;
  entityTable?: string;
  entityId?: string;
}): string {
  if (params.entityTable && params.entityId) {
    return `entity:${params.entityTable}:${params.entityId}`;
  }
  if (params.route) return `route:${params.route}`;
  return `type:${params.type || "general"}`;
}



type FcmTarget =
  | { token: string }
  | { topic: string }
  | { condition: string };

type FcmSendResult = {
  sent: boolean;
  providerMessageId?: string;
  invalidToken?: boolean;
  providerCode?: string;
};

function fcmMessage(
  target: FcmTarget,
  params: {
    title: string;
    body: string;
    route: string;
    type: string;
    entityTable?: string;
    entityId?: string;
  },
): Record<string, unknown> {
  const sound = notificationSoundProfile(params.type);
  const tag = notificationTag(params);
  const collapseKey = `grace_${params.type}`.slice(0, 64);
  return {
    ...target,
    notification: {
      title: params.title.slice(0, 120),
      body: params.body.slice(0, 220),
    },
    data: {
      type: params.type,
      route: params.route,
      entity_table: params.entityTable ?? "",
      entity_id: params.entityId ?? "",
      notification_tag: tag,
      title: params.title.slice(0, 120),
      body: params.body.slice(0, 220),
      click_action: "FLUTTER_NOTIFICATION_CLICK",
    },
    android: {
      priority: "HIGH",
      ttl: "86400s",
      collapse_key: collapseKey,
      notification: {
        channel_id: sound.channelId,
        sound: sound.sound.replace(".wav", ""),
        tag,
        color: "#0B5C7D",
        icon: "ic_stat_grace_connect",
      },
    },
    apns: {
      headers: {
        "apns-priority": "10",
        "apns-push-type": "alert",
        "apns-collapse-id": collapseKey,
      },
      payload: {
        aps: {
          // Keep private prayer, counselling and message text off the Lock Screen.
          alert: {
            title: "Grace Connect",
            body: "Open the app to see your update.",
          },
          badge: 1,
          sound: sound.sound,
        },
      },
    },
  };
}

async function sendFcmMessage(
  projectId: string,
  accessToken: string,
  message: Record<string, unknown>,
): Promise<FcmSendResult> {
  try {
    const response = await fetch(
      `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ message }),
      },
    );
    const body = await response.json().catch(() => ({})) as Record<
      string,
      unknown
    >;
    if (response.ok) {
      return {
        sent: true,
        providerMessageId: String(body.name ?? ""),
      };
    }

    const providerError = (body.error ?? {}) as Record<string, unknown>;
    const providerCode = String(providerError.status ?? response.status);
    const details = Array.isArray(providerError.details)
      ? providerError.details as Array<Record<string, unknown>>
      : [];
    const invalidToken = response.status === 404 ||
      details.some((detail) =>
        String(detail.errorCode ?? "") === "UNREGISTERED"
      );
    return { sent: false, invalidToken, providerCode };
  } catch (_error) {
    return { sent: false, invalidToken: false, providerCode: "NETWORK_ERROR" };
  }
}

async function sendFcmMessageWithRetry(
  projectId: string,
  accessToken: string,
  message: Record<string, unknown>,
): Promise<FcmSendResult> {
  const first = await sendFcmMessage(projectId, accessToken, message);
  if (first.sent || first.invalidToken) return first;
  return await sendFcmMessage(projectId, accessToken, message);
}


Deno.serve(async (request) => {
  const options = handleOptions(request);
  if (options) return options;
  if (request.method !== "POST") return jsonResponse({error:"POST required"},405);
  const bearer = request.headers.get("Authorization")?.match(/^Bearer (.+)$/i)?.[1];
  if (!bearer) return jsonResponse({error:"Sign in required"},401);
  const caller = anonClient(bearer);
  const {error} = await caller.rpc("gc_notice_console");
  if (error) return jsonResponse({error:"Super developer required"},403);
  const id = (await request.json().catch(()=>null))?.id;
  if (typeof id !== "string" || !/^[a-f0-9-]{36}$/i.test(id)) return jsonResponse({error:"Invalid notice"},400);
  try {
    const service = serviceClient();
    const account = JSON.parse(Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") || "{}");
    if (!account.project_id) throw Error();
    const access = await googleAccessToken(account);
    const {data, error:claimError} = await service.rpc("gc_claim_push",{p_id:id});
    if (claimError) throw Error();
    let failed = 0;
    for (let i=0;i<data.length;i+=8) {
      await Promise.all(data.slice(i,i+8).map(async (row: {android:boolean;title:string;body:string;device:string;token:string;lease:string})=>{
        const result = await sendFcmMessageWithRetry(account.project_id,access,fcmMessage({token:row.token},{
          title:row.title,body:row.body,entityTable:"gc_notices",entityId:id,
          type:row.android?"app_update":"policy_update",route:row.android?"/app-update":"/policy-updates"
        }));
        const {error:writeError} = await service.from("gc_deliveries")
          .update({status:result.sent?"sent":"failed"}).eq("notice",id).eq("device",row.device).eq("lease",row.lease);
        if (!result.sent || writeError) failed++;
      }));
    }
    return jsonResponse({processed:data.length,failed});
  } catch {
    return jsonResponse({error:"Check Firebase setup and retry pending devices."},503);
  }
});


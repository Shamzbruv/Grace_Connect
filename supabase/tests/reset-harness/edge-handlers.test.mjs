// Run the unmodified handler bodies in memory with synthetic Deno, HTTP and
// database services. Never bind a server or load any machine credentials.
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { stripTypeScriptTypes } from "node:module";
import { test } from "node:test";
import { runInNewContext } from "node:vm";
import * as play from "../../functions/_shared/google_play_subscription.ts";

async function handler(name, env, services) {
  const source = await readFile(
    new URL(`../../functions/${name}/index.ts`, import.meta.url),
    "utf8",
  );
  const code = stripTypeScriptTypes(source, { mode: "transform" })
    .replace(/^import [^;]+;/gm, "").replace(/^export /gm, "");
  let serve;
  runInNewContext(code, {
    Deno: {
      env: { get: (key) => env[key] },
      serve: (fn) => {
        serve = fn;
      },
    },
    Response,
    ArrayBuffer,
    Uint8Array,
    TextEncoder,
    URL,
    URLSearchParams,
    atob,
    btoa,
    ...services,
  });
  return (body, auth = true, lab = false) =>
    serve(
      new Request("https://local.invalid/", {
        method: "POST",
        body: JSON.stringify(body),
        headers: auth ? { Authorization: "Bearer sample", ...(lab ? {"x-grace-license-lab":"46"} : {}) } : {},
      }),
    );
}

test("catalog grants the trial exception only in test mode for the approved church", async () => {
  const church = {
    churchId: play.testChurchId,
    calculatedTier: { tierCode: "tier_0_50" },
    subscription: { status: "trialing", autoRenews: false, provider: null },
  };
  const env = {
    PLAY_BILLING_MODE: "test",
    PLAY_BILLING_TEST_CHURCH_ID: play.testChurchId,
    PLAY_PUBSUB_AUDIENCE: "sample",
    PLAY_PUBSUB_PUSH_ACCOUNT: "sample",
    PLAY_PUBSUB_SUBSCRIPTION: "sample",
    PLAY_PUBLISHER_SERVICE_ACCOUNT: JSON.stringify({
      client_email: "sample",
      private_key: "unused",
    }),
  };
  const post = await handler("google-play-church-billing", env, {
    ...play,
    createRemoteJWKSet: () => ({}),
    handleOptions: () => null,
    authenticatedUser: async () => ({ id: "leader" }),
    jsonResponse: (json, status = 200) => Response.json(json, { status }),
    serviceClient: () => ({
      rpc: async (name) => {
        assert.equal(name, "get_web_subscription_portal_context_internal");
        return { data: church };
      },
    }),
  });
  const catalog = async () =>
    (await post({ action: "catalog", churchId: church.churchId })).json();
  assert.deepEqual(await catalog(), {
    productId: "grace_connect_tier_0_50",
    testMode: true,
    trialBypass: true,
    basePlanIds: ["monthly", "quarterly", "annual"],
  });
  church.subscription.autoRenews = true;
  assert.equal((await catalog()).trialBypass, false);
  church.subscription.autoRenews = false;
  church.churchId = "another";
  assert.deepEqual(await catalog(), { productId: null });
  church.churchId = play.testChurchId;
  env.PLAY_BILLING_MODE = "production";
  assert.deepEqual(await catalog(), {
    productId: "grace_connect_tier_0_50",
    testMode: false,
    trialBypass: false,
    basePlanIds: ["monthly","quarterly","annual"],
    basePlanId: "monthly",
  });
  for (const tierCode of ["tier_0_50","tier_51_100","tier_101_150","tier_151_200","tier_201_300",
      "tier_301_400","tier_401_500","tier_501_700","tier_701_900","tier_901_1000"]) {
    church.calculatedTier.tierCode = tierCode;
    const current = await catalog();
    assert.equal(current.productId,"grace_connect_"+tierCode);
    assert.equal(current.trialBypass,false);
    assert.deepEqual(current.basePlanIds, Number(tierCode.split("_")[2])<=300
      ? ["monthly","quarterly","annual"] : ["monthly","quarterly"]);
  }
});

test("delivery checks authorization, routes both payloads and records retry outcomes without FCM", async () => {
  const id = "00000000-0000-4000-8000-000000000001";
  let approved = false;
  const messages = [], writes = [];
  const account = {
    project_id: "fixture",
    client_email: "sample",
    private_key: btoa("dummy"),
  };
  const post = await handler("deliver-account-notice", {
    SUPABASE_URL: "https://example.invalid",
    SUPABASE_ANON_KEY: "fixture",
    SUPABASE_SERVICE_ROLE_KEY: "fixture",
    FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify(account),
  }, {
    crypto: {
      subtle: {
        importKey: async () => ({}),
        sign: async () => new ArrayBuffer(0),
      },
    },
    createClient: () => ({
      rpc: async (name) => {
        if (name === "gc_notice_console") return { error: !approved };
        assert.equal(name, "gc_claim_push");
        return {
          data: [true, false].map((android) => ({
            android,
            title: "Sample",
            body: "Details",
            device: android ? "one" : "two",
            token: android ? "update" : "policy",
            lease: "sample",
          })),
        };
      },
      from: (table) => ({
        update: ({ status }) => {
          const write = { table, status };
          writes.push(write);
          return {
            eq(k, v) {
              write[k] = v;
              return this;
            },
          };
        },
      }),
    }),
    fetch: async (url, opts) => {
      if (url === "https://oauth2.googleapis.com/token") {
        return Response.json({ access_token: "mock" });
      }
      assert.equal(
        url,
        "https://fcm.googleapis.com/v1/projects/fixture/messages:send",
      );
      const { message } = JSON.parse(opts.body);
      messages.push(message);
      if (message.token === "policy") return Response.json({}, { status: 404 });
      const retry = messages.filter((m) => m.token === "update").length > 1;
      return Response.json({}, { status: retry ? 200 : 503 });
    },
  });
  assert.equal((await post({ id }, false)).status, 401);
  assert.equal((await post({ id })).status, 403);
  approved = true;
  assert.equal((await post({ id: "invalid" })).status, 400);
  assert.equal(messages.length, 0);
  assert.deepEqual(await (await post({ id })).json(), {
    processed: 2,
    failed: 1,
  });
  assert.equal(messages.length, 3);
  for (const { token, data } of messages) {
    assert.equal(data.entity_table, "gc_notices");
    assert.equal(data.entity_id, id);
    assert.equal(
      data.type,
      token === "update" ? "app_update" : "policy_update",
    );
    assert.equal(
      data.route,
      token === "update" ? "/app-update" : "/policy-updates",
    );
  }
  assert.deepEqual(writes.sort((a, b) => a.device.localeCompare(b.device)), [
    {
      table: "gc_deliveries",
      status: "sent",
      device: "one",
      notice: id,
      lease: "sample",
    },
    {
      table: "gc_deliveries",
      status: "failed",
      device: "two",
      notice: id,
      lease: "sample",
    },
  ]);
});

test('License lab confirms acknowledgement with Google, isolates evidence and refuses live checkout',async()=>{
 const churchId=play.testChurchId, productId='grace_connect_tier_0_50';
 const env={PLAY_BILLING_MODE:'test',PLAY_BILLING_TEST_CHURCH_ID:churchId,
   PLAY_PUBSUB_AUDIENCE:'sample',PLAY_PUBSUB_PUSH_ACCOUNT:'sample',PLAY_PUBSUB_SUBSCRIPTION:'sample',
   PLAY_PUBLISHER_SERVICE_ACCOUNT:JSON.stringify({client_email:'sample',private_key:'unused'})};
 const line={productId,expiryTime:'2090-01-01T00:00:00Z',autoRenewingPlan:{autoRenewEnabled:true},
   offerDetails:{basePlanId:'monthly',offerId:'one-month-free'},offerPhase:{freeTrial:{}}};
 const snapshot={testPurchase:{},subscriptionState:'SUBSCRIPTION_STATE_ACTIVE',
   acknowledgementState:'ACKNOWLEDGEMENT_STATE_PENDING',lineItems:[line],
   externalAccountIdentifiers:{obfuscatedExternalAccountId:'account'}};
 let acks=0, reads=0, permitted=false, confirm=false;
 const evidence=[],applied=[],starts=[];
 const post=await handler('google-play-church-billing',env,{
   accessTokenFromRequest:r=>r.headers.get('Authorization'),
   anonClient:()=>({rpc:async()=>({data:permitted})}),
   ...play,crypto,AbortSignal,createRemoteJWKSet:()=>({}),handleOptions:()=>null,
   authenticatedUser:async()=>({id:'leader'}),jsonResponse:(json,status=200)=>Response.json(json,{status}),
   importPKCS8:async()=>({}),SignJWT:class {
    setProtectedHeader(){return this} setIssuer(){return this} setAudience(){return this}
    setIssuedAt(){return this} setExpirationTime(){return this} sign(){return 'fixture'}
   },
   fetch:async url=>{
     if(url.endsWith('/generatedApks/45'))return Response.json({generatedApks:[{id:'private'}]});
     if(url.endsWith('/generatedApks/46'))return new Response(null,{status:404});
     if(url.includes('oauth2')) return Response.json({access_token:'sample',expires_in:3600});
     if(url.endsWith(':acknowledge')){
       acks++;
       if(confirm)snapshot.acknowledgementState='ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED';
       return new Response(null,{status:204});
     }
     reads++;
     return Response.json(snapshot);
   },
   serviceClient:()=>({rpc:async(name,args)=>{
     if(name==='get_web_subscription_portal_context_internal')return {data:{churchId,calculatedTier:{tierCode:'tier_0_50'}}};
     if(name==='play_lab_status')return {data:{permitted,churchId}};
     if(['begin_play_lab','start_google_play_test_internal'].includes(name)){starts.push(name);return {data:{sessionId:'fake'}}}
     if(name==='apply_google_play_test_internal'){applied.push(args);return {data:{accepted:true,state:args.p_access_state}}}
     if(name==='record_play_lab'){evidence.push(args);return {data:true}}
     throw Error('Unexpected RPC');
   }})
 });
 const probe={action:'operator_catalog',checkBuild46:true};
 assert.equal((await post(probe,false)).status,403);assert.equal((await post(probe)).status,403);
 const status={action:'license_status',churchId};
 assert.equal((await post(status)).status,403);permitted=true;
 assert.equal((await post(status)).status,200);
 assert.deepEqual(await (await post(probe)).json(),{status:[
   {versionCode:45,http:200,found:true},{versionCode:46,http:404,found:false}
 ]});
 assert.equal((await post({...status,churchId:'other'})).status,403);
 const begin={action:'begin',churchId,productId,testMode:true,...line.offerDetails};
 assert.equal((await post(begin,true,true)).status,200);
 assert.equal((await post(begin)).status,200);
 assert.deepEqual(starts,['begin_play_lab','start_google_play_test_internal']);
 const verify=()=>post({action:'verify',purchaseToken:'test-token'},true,true);
 assert.equal((await verify()).status,503);assert.equal(evidence.length,0);
 confirm=true;
 assert.equal((await verify()).status,200);assert.equal(reads,4);
 assert.ok(evidence[0].p_ack && evidence[0].p_trial);
 assert.equal((await verify()).status,200);assert.equal(acks,2);
 line.expiryTime='2090-02-01T00:00:00Z';line.offerPhase={basePrice:{}};
 assert.equal((await verify()).status,200);assert.equal(evidence.at(-1).p_trial,false);
 snapshot.subscriptionState='SUBSCRIPTION_STATE_CANCELED';
 assert.equal((await verify()).status,200);
 assert.equal(applied.at(-1).p_access_state,'active');assert.equal(applied.at(-1).p_auto_renews,false);
 snapshot.subscriptionState='SUBSCRIPTION_STATE_EXPIRED';
 assert.equal((await verify()).status,200);assert.equal(applied.at(-1).p_access_state,'cancelled');
 delete snapshot.testPurchase;
 assert.equal((await verify()).status,409);
 env.PLAY_BILLING_MODE='production';
 assert.equal((await post(status)).status,403);
 assert.equal((await post({...begin,testMode:false},true,true)).status,403);
 assert.equal((await verify()).status,403);
});
